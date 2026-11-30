// ============================================================================
// Grafun combined atmospheric LUT baker - full-spectrum transmittance + H2020 MS
//
// Builds THREE coordinated raw RGBA32F LUT files in one CUDA executable, in order:
//
// Earth geometry for the cumulative transmittance/column LUT:
//   integrate near-side air -> SKIP Earth interior -> integrate far-side air.
//   No optional mode. Solid Earth is still opaque in H2020 ground-hit logic.
//   This is intentionally NOT physical line-of-sight transmission through Earth.
//
// 1) transmittance.bin (1024 x 1024):
//      RGB = effective D65/CIE-referenced SigmaRGB for Rayleigh + Mie.
//      A   = independent Mie Sigma (Mie optical depth = betaM * Mie column).
//    IMPORTANT: each wavelength is evaluated first:
//      T(lambda) = exp[-betaR(lambda)*C_R - betaM*C_M]
//      T(lambda) -> CIE 1931 XYZ -> linear sRGB, normalized by D65 reference
//      RGB -> SigmaRGB = -ln(T_RGB).
//    It does NOT convert RGB optical depth and then exponentiate it.
//    Ozone remains a separate ozone_sigma_v3.bin LUT and is not included here.
//
// 2) ozone_sigma_v3.bin (1024 x 1024):
//      RGB = effective ozone Sigma = -ln(T_ozone_RGB), where every wavelength
//            uses T_ozone(lambda)=exp(-sigma_ozone(lambda)*ozone_column).
//      Nonnegative D65/CIE-derived response weights avoid negative channel
//      clipping and PAVA flat plateaus. A=1.0 (reserved).
//      Uses the SAME physical ozone column LUT as the transmittance and MS.
//
// 3) multiscattering_L2_to_LN.bin (MS_WIDTH x MS_HEIGHT):
//      RGB = D65/CIE-integrated spectral Hillaire-2020 transfer LUT:
//            Psi_ms(lambda) = L_2ndorder(lambda) / (1 - f_ms(lambda)).
//      A   = 1 - D65-luminance-weighted mean(f_ms(lambda)), diagnostic only.
//    Every wavelength solves L2, f_ms and Psi_ms independently BEFORE the
//    spectral result is integrated to XYZ and converted to normalized linear RGB.
//    Rayleigh and ozone are wavelength-dependent; Mie remains gray, matching
//    the existing Grafun BETA_M_EXT parameterization.
//    Ozone remains absorption-only and never enters sigma_s.
//
// Ozone cross sections are read from ozone_xs_223K.txt (wavelength_nm and
// sigma_cm2_per_molecule; the original 4-column Bremen o3_223l.dat format is
// also accepted, using columns 1 and 3). The ozone profile is triangular from
// 10 to 40 km, peaks at 25 km, and defaults to 250 DU in this source.
// The second LUT is generated from the same ozone column used by spectral MS.
// RGB Sigma is not used as input to MS: MS keeps wavelength-wise absorption.
//
// Spectral settings:
//   380..780 nm inclusive, 1 nm default (401 samples).
//   D65 input: cie_d65.csv (wavelength_nm, relative_power).
//   CIE input: CIE_xyz_1931_2deg.csv (wavelength_nm, xbar, ybar, zbar).
//   Compile with -DSPECTRAL_STEP_NM=5 for a faster 81-sample bake.
//
// Compile (RTX 5060 Laptop, CUDA 12.8+):
//   nvcc -O3 -std=c++17 -arch=sm_120 -DSPECTRAL_STEP_NM=1 Grafun_Combined_Atmosphere_LUT_Baker_H2020_FullSpectralTransmittance.cu -o Grafun_FullSpectralMS.exe
//
// Run (input files resolved beside the executable by default):
//   Grafun_ThreeLUTs.exe [transmittance.bin] [multiscattering_L2_to_LN.bin]
//     [ozone_xs_223K.txt] [cie_d65.csv] [CIE_xyz_1931_2deg.csv]
//     [vertical_DU] [ozone_sigma_v3.bin]
// Output ORDER is always transmittance -> ozone Sigma -> multiscattering,
// regardless of command-line argument ordering (legacy args kept compatible).
//
// Optional:
//   -DLUT_STEPS=30000
//   -DMS_WIDTH=1024 -DMS_HEIGHT=512
//   -DMS_DIRECTIONS=48 -DMS_RAY_STEPS=24
//   -DSUN_SIZE=100
// ============================================================================

#include <cuda_runtime.h>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <limits>
#include <iostream>
#include <vector>
#include <algorithm>
#include <cerrno>
#include <sstream>
#include <string>
#include <type_traits>

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

// ==================== SHARED ATMOSPHERE PARAMETERS ====================
// One authoritative extinction/scattering parameter set.
// Units: km^-1. Transmittance uses wavelength-dependent Rayleigh and gray Mie
// extinction; the H2020 MS LUT also uses SSA.
namespace atmosphere_params {
constexpr double BETA_M_EXTINCTION = 0.5*0.003996;
constexpr double MIE_SSA = 0.92;  // Keep original single-scattering albedo.
constexpr double MIE_G   = 0.76; // Keep original Henyey-Greenstein anisotropy.
constexpr double GROUND_ALBEDO = 0.1;
constexpr double H_RAYLEIGH = 8.0;
constexpr double H_MIE = 1.2;

__host__ __device__ constexpr double betaRayleigh(int channel)
{
    return channel == 0 ? 0.005802
         : channel == 1 ? 0.013558
                        : 0.033100;
}
} // namespace atmosphere_params


// ==================== Optical-depth LUT ====================
namespace trans {
// --------------------------------------------------------------------------
// LUT and spectral configuration
// --------------------------------------------------------------------------
constexpr int WIDTH  = 1024;
constexpr int HEIGHT = 1024;

#ifndef LUT_STEPS
#define LUT_STEPS 30000
#endif
#ifndef SPECTRAL_MIN_NM
#define SPECTRAL_MIN_NM 380
#endif
#ifndef SPECTRAL_MAX_NM
#define SPECTRAL_MAX_NM 780
#endif
#ifndef SPECTRAL_STEP_NM
#define SPECTRAL_STEP_NM 1
#endif

constexpr int STEPS = LUT_STEPS;
constexpr int SPECTRAL_COUNT =
    (SPECTRAL_MAX_NM - SPECTRAL_MIN_NM) / SPECTRAL_STEP_NM + 1;
static_assert(STEPS >= 2, "STEPS must be at least 2 for two atmosphere intervals");
static_assert(SPECTRAL_STEP_NM > 0 &&
              (SPECTRAL_MAX_NM - SPECTRAL_MIN_NM) % SPECTRAL_STEP_NM == 0,
              "SPECTRAL_STEP_NM must divide the wavelength interval");
static_assert(SPECTRAL_COUNT * sizeof(double) * 8 <= 64 * 1024,
              "Spectral constant-memory table exceeds CUDA constant memory");

// --------------------------------------------------------------------------
// Earth geometry and atmosphere parameters (km, km^-1)
// --------------------------------------------------------------------------
constexpr double R_GROUND = 6371.0;
constexpr double H_ATMOSPHERE = 100.0;
constexpr double R_TOP = R_GROUND + H_ATMOSPHERE;
constexpr double HR = atmosphere_params::H_RAYLEIGH;
constexpr double HM = atmosphere_params::H_MIE;
constexpr double BETA_R_550 = 0.013558;
constexpr double BETA_M_EXT = atmosphere_params::BETA_M_EXTINCTION;
constexpr double RGB_TRANSMITTANCE_EPS = 1e-20;
constexpr double OZONE_LOW_KM = 10.0;
constexpr double OZONE_PEAK_KM = 25.0;
constexpr double OZONE_HIGH_KM = 40.0;
constexpr double OZONE_HALF_WIDTH_KM = 15.0;
constexpr double XYZ_TO_RGB[3][3] = {
    { 3.2404542, -1.5371385, -0.4985314},
    {-0.9692660,  1.8760108,  0.0415560},
    { 0.0556434, -0.2040259,  1.0572252}
};

struct RGBA { float r, g, b, a; };
static_assert(sizeof(RGBA) == 16, "RGBA must be exactly 16 bytes");

// Each wavelength stores Rayleigh extinction, ozone absorption cross-section
// and D65-weighted CIE XYZ integration weights.
struct SpectralSample {
    double betaR;
    double ozoneSigmaCm2; // cm^2 / molecule
    double weightX;
    double weightY;
    double weightZ;
    // Positive channel response kernels: robust effective ozone transmittance.
    double positiveR;
    double positiveG;
    double positiveB;
};
static_assert(sizeof(SpectralSample) == 8 * sizeof(double),
              "Unexpected spectral sample layout");
__constant__ SpectralSample deviceSpectrum[SPECTRAL_COUNT];
__constant__ double deviceBaseLinearRGB[3];
__constant__ double deviceBasePositiveRGB[3];
__constant__ double deviceBaseY;

struct ColumnData {
    double rayleigh;
    double mie;
    double ozoneProfileKm;
};
static_assert(sizeof(ColumnData) == 3 * sizeof(double),
              "Physical column LUT texel must contain three doubles");

__device__ inline double ozoneProfileDensity(double altitudeKm) {
    if (altitudeKm < OZONE_LOW_KM || altitudeKm > OZONE_HIGH_KM)
        return 0.0;
    return fmin(1.0, fmax(0.0,
        1.0 - fabs(altitudeKm - OZONE_PEAK_KM) / OZONE_HALF_WIDTH_KM));
}

struct Row2 { double x, y; };
struct Row4 { double x, y, z, w; };

// --------------------------------------------------------------------------
// Host-side spectral table loading. Header lines are ignored; numeric data
// may be comma, semicolon, tab, or whitespace separated.
// --------------------------------------------------------------------------
static std::vector<double> extractNumbers(const std::string& line) {
    std::string cleaned = line;
    const size_t comment = cleaned.find('#');
    if (comment != std::string::npos) cleaned.resize(comment);
    for (char& c : cleaned)
        if (c == ',' || c == ';' || c == '\t') c = ' ';

    std::vector<double> values;
    std::istringstream stream(cleaned);
    std::string token;
    while (stream >> token) {
        for (char& c : token)
            if (c == 'D' || c == 'd') c = 'E';
        char* tail = nullptr;
        errno = 0;
        const double value = std::strtod(token.c_str(), &tail);
        if (tail != token.c_str() && *tail == '\0' &&
            errno != ERANGE && std::isfinite(value))
            values.push_back(value);
    }
    return values;
}

template <typename Row>
static bool loadNumericTable(const std::string& path,
                             size_t requiredColumns,
                             std::vector<Row>& rows) {
    std::ifstream file(path);
    if (!file) {
        std::cerr << "Cannot open spectral input table: " << path << '\n';
        return false;
    }

    std::string line;
    while (std::getline(file, line)) {
        const size_t first = line.find_first_not_of(" \t\r\n");
        if (first == std::string::npos || line[first] == '#') continue;
        const std::vector<double> v = extractNumbers(line);
        if (v.size() < requiredColumns) continue;

        Row row{};
        if constexpr (std::is_same<Row, Row2>::value) {
            row.x = v[0]; row.y = v[1];
        } else {
            row.x = v[0]; row.y = v[1]; row.z = v[2]; row.w = v[3];
        }
        if (!(row.x > 0.0) || !std::isfinite(row.x)) continue;
        rows.push_back(row);
    }

    std::sort(rows.begin(), rows.end(),
        [](const Row& a, const Row& b) { return a.x < b.x; });
    if (rows.size() < 2) {
        std::cerr << "Not enough numeric rows in spectral table: " << path << '\n';
        return false;
    }

    std::vector<Row> uniqueRows;
    uniqueRows.reserve(rows.size());
    for (const Row& row : rows) {
        if (!uniqueRows.empty() && std::abs(uniqueRows.back().x - row.x) < 1e-9)
            uniqueRows.back() = row;
        else
            uniqueRows.push_back(row);
    }
    rows.swap(uniqueRows);
    return true;
}

// Load ozone absorption cross sections. Accept either the compact two-column
// format (wavelength_nm, sigma_cm2_per_molecule), or the original Bremen
// four-column format (wavelength_nm, wavenumber_cm-1, sigma, sigma_error).
// For the four-column source, the third numeric column is the cross section.
static bool loadOzoneCrossSectionTable(const std::string& path,
                                       std::vector<Row2>& rows) {
    std::ifstream file(path);
    if (!file) {
        std::cerr << "Cannot open ozone cross-section table: " << path << '\n';
        return false;
    }

    std::string line;
    while (std::getline(file, line)) {
        const size_t first = line.find_first_not_of(" \t\r\n");
        if (first == std::string::npos || line[first] == '#') continue;
        for (char& c : line)
            if (c == ',' || c == ';' || c == '\t') c = ' ';

        std::istringstream stream(line);
        std::vector<double> values;
        double value = 0.0;
        while (stream >> value) {
            if (std::isfinite(value)) values.push_back(value);
        }
        // Text headers naturally fail at the first token and are skipped.
        if (values.size() < 2) continue;

        const double wavelength = values[0];
        const double sigma = values.size() >= 4 ? values[2] : values[1];
        if (!(wavelength > 0.0) || !(sigma >= 0.0) ||
            !std::isfinite(wavelength) || !std::isfinite(sigma))
            continue;
        rows.push_back(Row2{wavelength, sigma});
    }

    std::sort(rows.begin(), rows.end(),
        [](const Row2& a, const Row2& b) { return a.x < b.x; });
    std::vector<Row2> uniqueRows;
    uniqueRows.reserve(rows.size());
    for (const Row2& row : rows) {
        if (!uniqueRows.empty() &&
            std::abs(uniqueRows.back().x - row.x) < 1e-9)
            uniqueRows.back() = row;
        else
            uniqueRows.push_back(row);
    }
    rows.swap(uniqueRows);

    if (rows.size() < 2) {
        std::cerr << "Not enough valid ozone cross-section rows in: "
                  << path << '\n';
        return false;
    }
    return true;
}

template <typename Row, typename Getter>
static bool sampleLinear(const std::vector<Row>& rows,
                         double wavelength,
                         Getter getter,
                         double& result) {
    if (rows.size() < 2 || wavelength < rows.front().x ||
        wavelength > rows.back().x)
        return false;

    auto it = std::lower_bound(rows.begin(), rows.end(), wavelength,
        [](const Row& row, double x) { return row.x < x; });
    if (it == rows.begin()) { result = getter(*it); return true; }
    if (it == rows.end()) { result = getter(rows.back()); return true; }
    if (std::abs(it->x - wavelength) < 1e-10) {
        result = getter(*it);
        return true;
    }
    const Row& b = *it;
    const Row& a = *(it - 1);
    const double t = (wavelength - a.x) / (b.x - a.x);
    result = getter(a) + (getter(b) - getter(a)) * t;
    return std::isfinite(result);
}

static bool prepareSpectrum(const std::string& ozonePath,
                            const std::string& d65Path,
                            const std::string& ciePath,
                            std::vector<SpectralSample>& spectrum,
                            double baseLinearRGB[3],
                            double& baseY) {
    std::vector<Row2> ozoneRows;
    std::vector<Row2> d65Rows;
    std::vector<Row4> cieRows;
    if (!loadOzoneCrossSectionTable(ozonePath, ozoneRows) ||
        !loadNumericTable(d65Path, 2, d65Rows) ||
        !loadNumericTable(ciePath, 4, cieRows))
        return false;

    spectrum.resize(SPECTRAL_COUNT);
    double baseXYZ[3] = {0.0, 0.0, 0.0};
    double basePositiveRGB[3] = {0.0, 0.0, 0.0};

    for (int i = 0; i < SPECTRAL_COUNT; ++i) {
        const double lambda = double(SPECTRAL_MIN_NM + i * SPECTRAL_STEP_NM);
        double ozoneSigma = 0.0;
        double d65 = 0.0, xbar = 0.0, ybar = 0.0, zbar = 0.0;

        if (!sampleLinear(ozoneRows, lambda,
                [](const Row2& r) { return r.y; }, ozoneSigma) ||
            !sampleLinear(d65Rows, lambda,
                [](const Row2& r) { return r.y; }, d65) ||
            !sampleLinear(cieRows, lambda,
                [](const Row4& r) { return r.y; }, xbar) ||
            !sampleLinear(cieRows, lambda,
                [](const Row4& r) { return r.z; }, ybar) ||
            !sampleLinear(cieRows, lambda,
                [](const Row4& r) { return r.w; }, zbar)) {
            std::cerr << "Ozone/D65/CIE tables do not cover "
                      << lambda << " nm.\n";
            return false;
        }
        if (ozoneSigma < 0.0 || d65 < 0.0 ||
            xbar < 0.0 || ybar < 0.0 || zbar < 0.0) {
            std::cerr << "Negative ozone/D65/CIE spectral data at "
                      << lambda << " nm.\n";
            return false;
        }

        const double endpointWeight =
            (i == 0 || i == SPECTRAL_COUNT - 1) ? 0.5 : 1.0;
        const double common = d65 * endpointWeight * double(SPECTRAL_STEP_NM);
        const double wx = common * xbar;
        const double wy = common * ybar;
        const double wz = common * zbar;
        baseXYZ[0] += wx;
        baseXYZ[1] += wy;
        baseXYZ[2] += wz;

        // Rayleigh spectral law calibrated to Grafun's existing 550 nm value.
        const double betaR = BETA_R_550 * pow(550.0 / lambda, 4.0);
        // Signed XYZ->RGB kernels can become negative. The ozone LUT instead
        // uses positive kernels, avoiding a hard clamp before -log(). This is
        // a stable effective-RGB spectral approximation, not exact CIE RGB.
        const double positiveR = fmax(0.0,
            XYZ_TO_RGB[0][0] * wx + XYZ_TO_RGB[0][1] * wy + XYZ_TO_RGB[0][2] * wz);
        const double positiveG = fmax(0.0,
            XYZ_TO_RGB[1][0] * wx + XYZ_TO_RGB[1][1] * wy + XYZ_TO_RGB[1][2] * wz);
        const double positiveB = fmax(0.0,
            XYZ_TO_RGB[2][0] * wx + XYZ_TO_RGB[2][1] * wy + XYZ_TO_RGB[2][2] * wz);
        basePositiveRGB[0] += positiveR;
        basePositiveRGB[1] += positiveG;
        basePositiveRGB[2] += positiveB;
        spectrum[i] = SpectralSample{
            betaR, ozoneSigma, wx, wy, wz, positiveR, positiveG, positiveB};
    }

    for (int c = 0; c < 3; ++c)
        baseLinearRGB[c] = XYZ_TO_RGB[c][0] * baseXYZ[0] +
                           XYZ_TO_RGB[c][1] * baseXYZ[1] +
                           XYZ_TO_RGB[c][2] * baseXYZ[2];
    baseY = baseXYZ[1];
    for (int c = 0; c < 3; ++c) {
        if (!(basePositiveRGB[c] > 1e-20) || !std::isfinite(basePositiveRGB[c])) {
            std::cerr << "Invalid positive ozone spectral response for channel "
                      << c << "\n";
            return false;
        }
    }

    for (int c = 0; c < 3; ++c) {
        if (!(baseLinearRGB[c] > 1e-20) || !std::isfinite(baseLinearRGB[c])) {
            std::cerr << "Invalid D65 reference linear-sRGB channel " << c
                      << ". Check D65/CIE input files.\n";
            return false;
        }
    }
    if (!(baseY > 1e-20) || !std::isfinite(baseY)) {
        std::cerr << "Invalid D65 photopic Y reference.\n";
        return false;
    }

    std::cout << "Full-spectrum atmosphere reference loaded:\n"
              << "  Ozone cross-section: " << ozonePath
              << " (" << ozoneRows.size() << " rows)\n"
              << "  D65 table: " << d65Path << " (" << d65Rows.size() << " rows)\n"
              << "  CIE table: " << ciePath << " (" << cieRows.size() << " rows)\n"
              << "  Wavelengths: " << SPECTRAL_MIN_NM << ".."
              << SPECTRAL_MAX_NM << " nm, step " << SPECTRAL_STEP_NM
              << " nm, " << SPECTRAL_COUNT << " samples\n"
              << "  Reference: D65 SPD + CIE 1931 2-degree observer\n"
              << "  Rayleigh: betaR(lambda)=0.013558*(550/lambda)^4 km^-1\n"
              << "  Mie extinction: gray " << BETA_M_EXT << " km^-1\n"
              << "  Ozone cross section: cm^2/molecule\n"
              << "  Base linear RGB: [" << baseLinearRGB[0] << ", "
              << baseLinearRGB[1] << ", " << baseLinearRGB[2] << "]\n";
    return true;
}

// --------------------------------------------------------------------------
// Ray-sphere intersection and cumulative column integration.
// ALWAYS SKIP the Earth interior and CONTINUE in the far-side atmosphere.
// Integration domains for rays intersecting the Earth:
//   [0, groundEntry] U [groundExit, atmosphereExit]
//   (groundEntry, groundExit) contributes exactly zero column density.
// Rays missing the Earth are integrated once: [0, atmosphereExit].
// This intentionally models a transparent/ignored solid Earth for the column
// LUT. It is NOT a physical ground-occluded line-of-sight transmittance.
// The H2020 view-ray integrator still stops at the ground and handles ground
// reflection separately; sun-disk visibility is also evaluated separately.
// --------------------------------------------------------------------------
__device__ double raySphereDistance(double r, double mu, double sphereRadius) {
    const double discriminant = sphereRadius * sphereRadius -
                                r * r * (1.0 - mu * mu);
    if (discriminant < 0.0) return -1.0;
    const double distance = -r * mu + sqrt(discriminant);
    return distance >= 0.0 ? distance : -1.0;
}

// Integrate only a strictly atmospheric path interval; the ray parameter t
// remains relative to the ORIGINAL ray origin on both sides of the Earth.
__device__ inline void addAtmosphericInterval(
    double r, double mu, double tBegin, double tEnd,
    int steps, ColumnData& columns)
{
    if (steps <= 0 || tEnd <= tBegin) return;
    const double ds = (tEnd - tBegin) / double(steps);
    for (int i = 0; i < steps; ++i) {
        const double t = tBegin + (double(i) + 0.5) * ds;
        const double radius = sqrt(fmax(0.0,
            r * r + t * t + 2.0 * r * mu * t));
        // The interval endpoints are outside the ground sphere by construction.
        // Clamp only tiny floating-point roundoff at the surface.
        const double h = fmax(radius - R_GROUND, 0.0);
        columns.rayleigh += exp(-h / HR) * ds;
        columns.mie += exp(-h / HM) * ds;
        columns.ozoneProfileKm += ozoneProfileDensity(h) * ds;
    }
}

__device__ ColumnData computeColumns(double altitudeKm, double mu) {
    altitudeKm = fmin(fmax(altitudeKm, 0.0), H_ATMOSPHERE);
    mu = fmin(fmax(mu, -1.0), 1.0);
    const double r = R_GROUND + altitudeKm;
    const double distanceToTop = raySphereDistance(r, mu, R_TOP);
    ColumnData columns{0.0, 0.0, 0.0};
    if (distanceToTop <= 0.0) return columns;

    double nearEnd = distanceToTop;
    double farBegin = distanceToTop; // Empty far interval unless ray hits Earth.

    if (mu < 0.0) {
        const double groundDiscriminant =
            R_GROUND * R_GROUND - r * r * (1.0 - mu * mu);
        if (groundDiscriminant > 0.0) {
            const double root = sqrt(groundDiscriminant);
            const double entry = fmax(0.0, -r * mu - root);
            const double exit = -r * mu + root;
            if (exit > entry && exit < distanceToTop) {
                nearEnd = entry;
                farBegin = exit;
            }
        }
    }

    const double nearLength = nearEnd;
    const double farLength = distanceToTop - farBegin;

    // Split the existing STEPS budget between the two atmosphere intervals.
    // This avoids performing another STEPS iterations through the far side.
    int nearSteps = STEPS;
    int farSteps = 0;
    if (farLength > 0.0) {
        if (nearLength > 0.0) {
            const double fraction = nearLength / (nearLength + farLength);
            nearSteps = int(fraction * STEPS + 0.5);
            if (nearSteps < 1) nearSteps = 1;
            if (nearSteps > STEPS - 1) nearSteps = STEPS - 1;
            farSteps = STEPS - nearSteps;
        } else {
            nearSteps = 0;
            farSteps = STEPS;
        }
    }

    addAtmosphericInterval(r, mu, 0.0, nearEnd, nearSteps, columns);
    addAtmosphericInterval(r, mu, farBegin, distanceToTop, farSteps, columns);
    return columns;
}

// Spectral transmission -> normalized CIE linear RGB -> effective Sigma RGB.
// The wavelength integral is completed BEFORE the logarithm, exactly as
// requested. No RGB optical-depth averaging is performed.
// Alpha stores the independent gray-Mie optical depth (Mie Sigma), which is
// exactly betaM * integrated Mie density column because Mie extinction is
// wavelength-independent in this atmosphere model.
__device__ inline RGBA spectralColumnsToSigma(const ColumnData& columns) {
    double X = 0.0;
    double Y = 0.0;
    double Z = 0.0;

    #pragma unroll 1
    for (int k = 0; k < SPECTRAL_COUNT; ++k) {
        const SpectralSample sample = deviceSpectrum[k];
        const double tau = sample.betaR * columns.rayleigh +
                           BETA_M_EXT * columns.mie;
        const double Tlambda = exp(-fmax(tau, 0.0));
        X += sample.weightX * Tlambda;
        Y += sample.weightY * Tlambda;
        Z += sample.weightZ * Tlambda;
    }

    // Explicit requested order: spectral T(lambda) -> XYZ -> linear sRGB
    // -> normalized T_RGB -> effective SigmaRGB. Do not clamp above 1:
    // chromatic filtering can make a channel exceed its D65 reference.
    const double R = XYZ_TO_RGB[0][0] * X +
                     XYZ_TO_RGB[0][1] * Y +
                     XYZ_TO_RGB[0][2] * Z;
    const double G = XYZ_TO_RGB[1][0] * X +
                     XYZ_TO_RGB[1][1] * Y +
                     XYZ_TO_RGB[1][2] * Z;
    const double B = XYZ_TO_RGB[2][0] * X +
                     XYZ_TO_RGB[2][1] * Y +
                     XYZ_TO_RGB[2][2] * Z;

    const double transmissionR = R / deviceBaseLinearRGB[0];
    const double transmissionG = G / deviceBaseLinearRGB[1];
    const double transmissionB = B / deviceBaseLinearRGB[2];

    // Only floor nonpositive/out-of-gamut numerical results to protect log.
    const double safeR = fmax(RGB_TRANSMITTANCE_EPS, transmissionR);
    const double safeG = fmax(RGB_TRANSMITTANCE_EPS, transmissionG);
    const double safeB = fmax(RGB_TRANSMITTANCE_EPS, transmissionB);

    const double mieSigma = BETA_M_EXT * columns.mie;

    return RGBA{
        static_cast<float>(-log(safeR)),
        static_cast<float>(-log(safeG)),
        static_cast<float>(-log(safeB)),
        static_cast<float>(fmax(mieSigma, 0.0))
    };
}

__global__ void bakeLUT(RGBA* output, ColumnData* columnOutput) {
    const int x = blockIdx.x * blockDim.x + threadIdx.x;
    const int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= WIDTH || y >= HEIGHT) return;

    // Preserve the original texel-center LUT mapping.
    const double u = (double(x) + 0.5) / double(WIDTH);
    const double v = (double(y) + 0.5) / double(HEIGHT);
    const double mu = 2.0 * u - 1.0;
    const double altitudeKm = v * H_ATMOSPHERE;

    const ColumnData columns = computeColumns(altitudeKm, mu);
    const size_t index = size_t(y) * WIDTH + x;
    output[index] = spectralColumnsToSigma(columns);
    columnOutput[index] = columns;
}

// --------------------------------------------------------------------------
// Ozone Sigma LUT - second stage, computed from ALREADY INTEGRATED ozone
// columns. Exact same geometry (including intentional skip-Earth path) and
// effective DU as the multi-scattering kernels. No second 30,000-step march.
// Each wavelength contributes its own ozone spectral cross section BEFORE
// being integrated into the three effective RGB channels.
// --------------------------------------------------------------------------
__device__ inline RGBA ozoneColumnsToSigma(
    const ColumnData& columns, double ozoneColumnScale)
{
    const double moleculesPerCm2 = fmax(0.0,
        columns.ozoneProfileKm * ozoneColumnScale);
    double r = 0.0, g = 0.0, b = 0.0;

    #pragma unroll 1
    for (int k = 0; k < SPECTRAL_COUNT; ++k) {
        const SpectralSample s = deviceSpectrum[k];
        const double tau = fmax(0.0, s.ozoneSigmaCm2 * moleculesPerCm2);
        const double T = exp(-tau);
        r += s.positiveR * T;
        g += s.positiveG * T;
        b += s.positiveB * T;
    }

    // Positive normalized response is in [0, 1] apart from tiny roundoff.
    const double Tr = fmin(1.0, fmax(1e-30, r / deviceBasePositiveRGB[0]));
    const double Tg = fmin(1.0, fmax(1e-30, g / deviceBasePositiveRGB[1]));
    const double Tb = fmin(1.0, fmax(1e-30, b / deviceBasePositiveRGB[2]));
    return RGBA{float(-log(Tr)), float(-log(Tg)), float(-log(Tb)), 1.0f};
}

__global__ void bakeOzoneSigmaLUT(
    RGBA* output, const ColumnData* columnLut, double ozoneColumnScale)
{
    const int x = blockIdx.x * blockDim.x + threadIdx.x;
    const int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= WIDTH || y >= HEIGHT) return;
    const size_t index = size_t(y) * WIDTH + x;
    output[index] = ozoneColumnsToSigma(columnLut[index], ozoneColumnScale);
}

// --------------------------------------------------------------------------
// Little-endian float32 writer and debug sample output.
// --------------------------------------------------------------------------
void writeFloat32LE(std::ofstream& out, float value) {
    uint32_t bits = 0;
    std::memcpy(&bits, &value, sizeof(bits));
    const uint8_t bytes[4] = {
        static_cast<uint8_t>(bits & 0xFFu),
        static_cast<uint8_t>((bits >> 8) & 0xFFu),
        static_cast<uint8_t>((bits >> 16) & 0xFFu),
        static_cast<uint8_t>((bits >> 24) & 0xFFu)
    };
    out.write(reinterpret_cast<const char*>(bytes), 4);
}

void printSample(const std::vector<RGBA>& data, int x, int y) {
    const RGBA& p = data[size_t(y) * WIDTH + x];
    const double transR = std::exp(-double(p.r));
    const double transG = std::exp(-double(p.g));
    const double transB = std::exp(-double(p.b));
    std::cout << "\nSample (" << x << ", " << y << ")\n"
              << "SigmaRGB = (" << p.r << ", " << p.g << ", " << p.b << ")\n"
              << "Reconstructed effective T_RGB = ("
              << transR << ", " << transG << ", " << transB << ")\n"
              << "Mie Sigma (A) = " << p.a << " (Mie optical depth)\n";
}
} // namespace trans


#ifndef MS_WIDTH
#define MS_WIDTH 1024
#endif
#ifndef MS_HEIGHT
#define MS_HEIGHT 512
#endif
#ifndef MS_DIRECTIONS
#define MS_DIRECTIONS 48
#endif
#ifndef MS_RAY_STEPS
#define MS_RAY_STEPS 24
#endif
#ifndef SUN_SIZE
#define SUN_SIZE 100
#endif

namespace grafun_ms {

// --------------------------------------------------------------------------
// Shared atmosphere parameters. Distances are km; extinction is km^-1.
// The spectral-independent column LUT stores integrated density columns.
// --------------------------------------------------------------------------
static constexpr double PI = 3.1415926535897932384626433832795;
static constexpr double EARTH_RADIUS_KM = 6371.0;
static constexpr double ATMOSPHERE_HEIGHT_KM = 100.0;
static constexpr double TOP_RADIUS_KM = EARTH_RADIUS_KM + ATMOSPHERE_HEIGHT_KM;
static constexpr double RAYLEIGH_SCALE_HEIGHT_KM = atmosphere_params::H_RAYLEIGH;
static constexpr double MIE_SCALE_HEIGHT_KM = atmosphere_params::H_MIE;
static constexpr double BETA_M_EXT = atmosphere_params::BETA_M_EXTINCTION;
static constexpr double MIE_SSA = atmosphere_params::MIE_SSA;
static constexpr double MIE_G = atmosphere_params::MIE_G;
static constexpr double GROUND_ALBEDO = atmosphere_params::GROUND_ALBEDO;
static constexpr double OZONE_PROFILE_INTEGRAL_KM = 15.0;
static constexpr double MOLECULES_PER_CM2_PER_DU = 2.687e16;

struct Pixel { float r, g, b, a; };
static_assert(sizeof(Pixel) == 16, "RGBA32F pixel must be 16 bytes");

struct MSAccum {
    double X;
    double Y;
    double Z;
    double weightedFmsY;
};

struct ColumnSample {
    double rayleigh;
    double mie;
    double ozoneProfileKm;
};

__device__ inline double clampd(double x, double lo, double hi) {
    return fmin(hi, fmax(lo, x));
}

__device__ inline double rayRadius(double r, double mu, double t) {
    return sqrt(fmax(0.0, r*r + t*t + 2.0*r*mu*t));
}

__device__ inline double sphereFar(double r, double mu, double radius) {
    const double disc = radius * radius - r * r * (1.0 - mu * mu);
    if (disc < 0.0) return -1.0;
    return -r * mu + sqrt(fmax(disc, 0.0));
}

__device__ inline double groundNear(double r, double mu) {
    const double disc = EARTH_RADIUS_KM * EARTH_RADIUS_KM
                      - r * r * (1.0 - mu * mu);
    if (disc < 0.0) return -1.0;
    const double t = -r * mu - sqrt(fmax(disc, 0.0));
    return t >= 0.0 ? t : -1.0;
}

// Bilinear sample of the shared path-column LUT. Mapping is exactly the
// transmittance LUT mapping: u=0.5*mu+0.5, v=altitude/100 km.
__device__ inline ColumnSample sampleColumnLut(
    const trans::ColumnData* columnLut,
    double radiusKm,
    double mu)
{
    const double altitudeKm = clampd(
        radiusKm - EARTH_RADIUS_KM, 0.0, ATMOSPHERE_HEIGHT_KM);
    const double u = clampd(0.5 * mu + 0.5, 0.0, 1.0);
    const double v = clampd(altitudeKm / ATMOSPHERE_HEIGHT_KM, 0.0, 1.0);

    const double fx = clampd(u * double(trans::WIDTH) - 0.5,
                             0.0, double(trans::WIDTH - 1));
    const double fy = clampd(v * double(trans::HEIGHT) - 0.5,
                             0.0, double(trans::HEIGHT - 1));
    const int x0 = int(floor(fx));
    const int y0 = int(floor(fy));
    const int x1 = (x0 + 1 < trans::WIDTH) ? (x0 + 1) : (trans::WIDTH - 1);
    const int y1 = (y0 + 1 < trans::HEIGHT) ? (y0 + 1) : (trans::HEIGHT - 1);
    const double tx = fx - double(x0);
    const double ty = fy - double(y0);

    const trans::ColumnData p00 = columnLut[size_t(y0) * trans::WIDTH + x0];
    const trans::ColumnData p10 = columnLut[size_t(y0) * trans::WIDTH + x1];
    const trans::ColumnData p01 = columnLut[size_t(y1) * trans::WIDTH + x0];
    const trans::ColumnData p11 = columnLut[size_t(y1) * trans::WIDTH + x1];

    ColumnSample out{};
    out.rayleigh = (1.0 - ty) *
        ((1.0 - tx) * p00.rayleigh + tx * p10.rayleigh) +
        ty * ((1.0 - tx) * p01.rayleigh + tx * p11.rayleigh);
    out.mie = (1.0 - ty) *
        ((1.0 - tx) * p00.mie + tx * p10.mie) +
        ty * ((1.0 - tx) * p01.mie + tx * p11.mie);
    out.ozoneProfileKm = (1.0 - ty) *
        ((1.0 - tx) * p00.ozoneProfileKm + tx * p10.ozoneProfileKm) +
        ty * ((1.0 - tx) * p01.ozoneProfileKm + tx * p11.ozoneProfileKm);
    return out;
}

// Spectral solar transmittance from the precomputed cumulative physical
// columns. Ozone is wavelength-dependent absorption only; it never scatters.
__device__ inline double solarTransmittanceSpectral(
    const trans::ColumnData* columnLut,
    double betaR,
    double ozoneSigmaCm2,
    double ozoneColumnScale,
    double r,
    double mu)
{
    const ColumnSample columns = sampleColumnLut(columnLut, r, mu);
    const double tau = betaR * columns.rayleigh
                     + BETA_M_EXT * columns.mie
                     + ozoneSigmaCm2 * columns.ozoneProfileKm * ozoneColumnScale;
    return exp(-fmax(tau, 0.0));
}

__device__ inline double capSolidAngle(double halfAngle) {
    return 2.0 * PI * (1.0 - cos(halfAngle));
}

__device__ inline double intersectCapsSolidAngle(
    double alpha, double beta, double gamma)
{
    constexpr double EPS = 1e-6;
    alpha = clampd(alpha, 0.0, PI);
    beta  = clampd(beta,  0.0, PI);
    gamma = clampd(gamma, 0.0, PI);

    if (alpha >= PI - EPS) return capSolidAngle(beta);
    if (beta  >= PI - EPS) return capSolidAngle(alpha);
    if (gamma >= PI - EPS) return 0.0;
    if (gamma >= alpha + beta - EPS) return 0.0;
    if (gamma <= fabs(alpha - beta) + EPS)
        return capSolidAngle(fmin(alpha, beta));

    const double sa = sin(alpha);
    const double sb = sin(beta);
    const double sg = sin(gamma);
    if (sa < EPS || sb < EPS || sg < EPS) return 0.0;

    const double lambdaA = acos(clampd(
        (cos(beta) - cos(alpha) * cos(gamma)) / (sa * sg), -1.0, 1.0));
    const double lambdaB = acos(clampd(
        (cos(alpha) - cos(beta) * cos(gamma)) / (sb * sg), -1.0, 1.0));
    const double lambdaP = acos(clampd(
        (cos(gamma) - cos(alpha) * cos(beta)) / (sa * sb), -1.0, 1.0));

    const double omega = 2.0 * PI
        - 2.0 * (lambdaP
              + lambdaA * cos(alpha)
              + lambdaB * cos(beta));
    return clampd(omega, 0.0, capSolidAngle(fmin(alpha, beta)));
}

__device__ inline double sunDiskVisibility(double radiusKm, double muSun) {
    if (radiusKm <= EARTH_RADIUS_KM) return 0.0;
    const double earthHalfTheta = asin(clampd(
        EARTH_RADIUS_KM / radiusKm, 0.0, 1.0));
    const double sunHalfTheta =
        (0.25 * (double(SUN_SIZE) / 100.0)) * (PI / 180.0);
    const double sunSolidAngle = capSolidAngle(sunHalfTheta);
    if (sunSolidAngle <= 1e-20) return 0.0;
    const double gamma = acos(clampd(-muSun, -1.0, 1.0));
    const double overlap = intersectCapsSolidAngle(
        sunHalfTheta, earthHalfTheta, gamma);
    return clampd(
        fmax(0.0, sunSolidAngle - overlap) / sunSolidAngle, 0.0, 1.0);
}

__device__ inline void lutPoint(int ix, int iy,
                                double& radius,
                                double& muSun,
                                double& sinSun) {
    muSun = 2.0 * (double(ix) + 0.5) / double(MS_WIDTH) - 1.0;
    const double v = (double(iy) + 0.5) / double(MS_HEIGHT);
    const double h = ATMOSPHERE_HEIGHT_KM * v * v;
    radius = EARTH_RADIUS_KM + h;
    sinSun = sqrt(fmax(0.0, 1.0 - muSun*muSun));
}

__device__ inline void fibonacciDirection(int j,
                                          double& dx,
                                          double& dy,
                                          double& dz) {
    dy = 1.0 - 2.0 * (double(j) + 0.5) / double(MS_DIRECTIONS);
    const double radial = sqrt(fmax(0.0, 1.0 - dy*dy));
    const double phi = 2.39996322972865332223 * double(j);
    dx = radial * cos(phi);
    dz = radial * sin(phi);
}

// One wavelength of Hillaire 2020. L2(lambda), f_ms(lambda) and Psi_ms(lambda)
// are computed independently, then the D65/CIE weighted XYZ contribution is
// accumulated. Cumulative physical columns make spectral transmittance
// additive and avoid reintegrating every solar/view path for each wavelength.
__global__ void integrateH2020SpectralWavelength(
    MSAccum* accum,
    const trans::ColumnData* columnLut,
    int spectralIndex,
    double ozoneColumnScale)
{
    const int ix = blockIdx.x * blockDim.x + threadIdx.x;
    const int iy = blockIdx.y * blockDim.y + threadIdx.y;
    if (ix >= MS_WIDTH || iy >= MS_HEIGHT) return;

    const trans::SpectralSample spectral = trans::deviceSpectrum[spectralIndex];
    const double betaR = spectral.betaR;
    const double ozoneSigmaCm2 = spectral.ozoneSigmaCm2;

    double radius, muSun, sinSun;
    lutPoint(ix, iy, radius, muSun, sinSun);
    double angularL2Sum = 0.0;
    double angularFmsSum = 0.0;

    constexpr double GAUSS = 0.28867513459481288225;
    constexpr double ISOTROPIC_PHASE = 1.0 / (4.0 * PI);
    constexpr double FMS_MAX = 0.999;
    constexpr double DENOMINATOR_MIN = 0.001;

    for (int j = 0; j < MS_DIRECTIONS; ++j) {
        double dx, dy, dz;
        fibonacciDirection(j, dx, dy, dz);
        (void)dz;
        const double sunDotRay = clampd(
            dx * sinSun + dy * muSun, -1.0, 1.0);

        double distance = sphereFar(radius, dy, TOP_RADIUS_KM);
        if (distance <= 0.0) continue;
        const double groundDistance = groundNear(radius, dy);
        const bool hitsGround =
            groundDistance >= 0.0 && groundDistance < distance;
        if (hitsGround) distance = groundDistance;

        double viewT = 1.0;
        double rayL2ndorder = 0.0;
        double rayFms = 0.0;

        for (int i = 0; i < MS_RAY_STEPS; ++i) {
            const double u0 = double(i) / double(MS_RAY_STEPS);
            const double u1 = double(i + 1) / double(MS_RAY_STEPS);
            const double t0 = distance * u0 * u0;
            const double t1 = distance * u1 * u1;
            const double ds = t1 - t0;
            if (ds <= 0.0) continue;

            const double tm = 0.5 * (t0 + t1);
            const double off = ds * GAUSS;
            const double ts[2] = {tm - off, tm + off};
            double source[2] = {0.0, 0.0};
            double scatterCoeff[2] = {0.0, 0.0};

            for (int q = 0; q < 2; ++q) {
                const double rr = rayRadius(radius, dy, ts[q]);
                const double h = fmax(0.0, rr - EARTH_RADIUS_KM);
                const double rhoR = exp(-h / RAYLEIGH_SCALE_HEIGHT_KM);
                const double rhoM = exp(-h / MIE_SCALE_HEIGHT_KM);
                const double muS = clampd(
                    (radius * muSun + ts[q] * sunDotRay) /
                    fmax(rr, 1e-12), -1.0, 1.0);
                const double sunVisibility = sunDiskVisibility(rr, muS);
                double sunT = 0.0;
                if (sunVisibility > 0.0) {
                    sunT = solarTransmittanceSpectral(
                        columnLut, betaR, ozoneSigmaCm2,
                        ozoneColumnScale, rr, muS);
                }

                const double sigR = betaR * rhoR;
                const double sigM = BETA_M_EXT * rhoM;
                const double sigScatter = sigR + MIE_SSA * sigM;
                source[q] = sunT * sunVisibility *
                            sigScatter * ISOTROPIC_PHASE;
                scatterCoeff[q] = sigScatter;
            }

            // Cumulative columns at both endpoints along the same fixed ray.
            // Their difference is the physical segment column at this wavelength.
            const double r0 = rayRadius(radius, dy, t0);
            const double r1 = rayRadius(radius, dy, t1);
            const double mu0 = clampd(
                (radius * dy + t0) / fmax(r0, 1e-12), -1.0, 1.0);
            const double mu1 = clampd(
                (radius * dy + t1) / fmax(r1, 1e-12), -1.0, 1.0);
            const ColumnSample c0 = sampleColumnLut(columnLut, r0, mu0);
            const ColumnSample c1 = sampleColumnLut(columnLut, r1, mu1);

            const double segmentR = fmax(c0.rayleigh - c1.rayleigh, 0.0);
            const double segmentM = fmax(c0.mie - c1.mie, 0.0);
            const double segmentOzone = fmax(
                c0.ozoneProfileKm - c1.ozoneProfileKm, 0.0);
            const double tauSegment = betaR * segmentR
                                    + BETA_M_EXT * segmentM
                                    + ozoneSigmaCm2 * segmentOzone * ozoneColumnScale;
            const double effectiveExtinction = tauSegment / ds;
            const double stepT = exp(-fmax(tauSegment, 0.0));
            const double integratedWeight =
                tauSegment > 1e-12
                ? (1.0 - stepT) / fmax(effectiveExtinction, 1e-12)
                : ds;

            const double sourceAvg = 0.5 * (source[0] + source[1]);
            const double scatterAvg =
                0.5 * (scatterCoeff[0] + scatterCoeff[1]);
            rayL2ndorder += viewT * integratedWeight * sourceAvg;
            rayFms += viewT * integratedWeight * scatterAvg;
            viewT *= stepT;
        }

        if (hitsGround) {
            const double yGround = radius + groundDistance * dy;
            const double sunCos =
                (groundDistance * dx * sinSun + yGround * muSun) /
                EARTH_RADIUS_KM;
            if (sunCos > 0.0) {
                const double groundSunVisibility = sunDiskVisibility(
                    EARTH_RADIUS_KM + 1e-4,
                    clampd(sunCos, -1.0, 1.0));
                if (groundSunVisibility > 0.0) {
                    const double sunT = solarTransmittanceSpectral(
                        columnLut, betaR, ozoneSigmaCm2, ozoneColumnScale,
                        EARTH_RADIUS_KM + 1e-4,
                        clampd(sunCos, -1.0, 1.0));
                    rayL2ndorder += viewT * GROUND_ALBEDO / PI * sunCos *
                                    groundSunVisibility * sunT;
                }
            }
        }

        angularL2Sum += rayL2ndorder;
        angularFmsSum += rayFms;
    }

    const double L2ndorder = angularL2Sum / double(MS_DIRECTIONS);
    const double fms = clampd(
        angularFmsSum / double(MS_DIRECTIONS), 0.0, FMS_MAX);
    const double psiMs = L2ndorder /
        fmax(1.0 - fms, DENOMINATOR_MIN);

    const size_t index = size_t(iy) * MS_WIDTH + ix;
    MSAccum value = accum[index];
    value.X += spectral.weightX * psiMs;
    value.Y += spectral.weightY * psiMs;
    value.Z += spectral.weightZ * psiMs;
    value.weightedFmsY += spectral.weightY * fms;
    accum[index] = value;
}

__global__ void finalizeH2020Spectral(Pixel* output, const MSAccum* accum) {
    const int ix = blockIdx.x * blockDim.x + threadIdx.x;
    const int iy = blockIdx.y * blockDim.y + threadIdx.y;
    if (ix >= MS_WIDTH || iy >= MS_HEIGHT) return;

    const size_t index = size_t(iy) * MS_WIDTH + ix;
    const MSAccum a = accum[index];
    const double R = trans::XYZ_TO_RGB[0][0] * a.X +
                     trans::XYZ_TO_RGB[0][1] * a.Y +
                     trans::XYZ_TO_RGB[0][2] * a.Z;
    const double G = trans::XYZ_TO_RGB[1][0] * a.X +
                     trans::XYZ_TO_RGB[1][1] * a.Y +
                     trans::XYZ_TO_RGB[1][2] * a.Z;
    const double B = trans::XYZ_TO_RGB[2][0] * a.X +
                     trans::XYZ_TO_RGB[2][1] * a.Y +
                     trans::XYZ_TO_RGB[2][2] * a.Z;
    const double meanFmsY = a.weightedFmsY /
                            fmax(trans::deviceBaseY, 1e-20);

    output[index] = Pixel{
        static_cast<float>(R / fmax(trans::deviceBaseLinearRGB[0], 1e-20)),
        static_cast<float>(G / fmax(trans::deviceBaseLinearRGB[1], 1e-20)),
        static_cast<float>(B / fmax(trans::deviceBaseLinearRGB[2], 1e-20)),
        static_cast<float>(1.0 - meanFmsY)
    };
}

} // namespace grafun_ms



// ==================== Combined host entry points ====================

static bool cudaCheck(cudaError_t err, const char* where) {
    if (err == cudaSuccess) return true;
    std::cerr << where << " failed: " << cudaGetErrorString(err) << '\n';
    return false;
}


static std::string executableDirectory(const char* argv0) {
#ifdef _WIN32
    char modulePath[32768] = {};
    const DWORD length = GetModuleFileNameA(
        nullptr, modulePath, static_cast<DWORD>(sizeof(modulePath)));
    if (length > 0 && length < sizeof(modulePath)) {
        std::string fullPath(modulePath, length);
        const size_t slash = fullPath.find_last_of("\\/");
        if (slash != std::string::npos)
            return fullPath.substr(0, slash);
    }
#endif

    // Portable fallback: resolve argv[0] against the current directory.
    std::string fallback = (argv0 != nullptr) ? argv0 : "";
    const size_t slash = fallback.find_last_of("\\/");
    if (slash != std::string::npos)
        return fallback.substr(0, slash);
    return ".";
}

static std::string joinPath(const std::string& directory,
                            const std::string& filename) {
    if (filename.empty()) return directory;
    if (filename.size() >= 2 && filename[1] == ':')
        return filename; // Windows drive-absolute path.
    if (filename[0] == '\\' || filename[0] == '/')
        return filename; // Rooted/absolute path.
    if (directory.empty() || directory == ".")
        return directory + "\\" + filename;
    const char last = directory.back();
    if (last == '\\' || last == '/')
        return directory + filename;
    return directory + "\\" + filename;
}

static std::string baseNameOf(const std::string& path) {
    const size_t slash = path.find_last_of("\\/");
    return (slash == std::string::npos) ? path : path.substr(slash + 1);
}

static bool bakeTransmittance(
    const char* outputPath,
    trans::ColumnData** outDeviceColumns) {
    constexpr size_t pixelCount = size_t(trans::WIDTH) * trans::HEIGHT;
    constexpr size_t byteCount = pixelCount * sizeof(trans::RGBA);
    constexpr size_t columnBytes = pixelCount * sizeof(trans::ColumnData);

    *outDeviceColumns = nullptr;
    trans::RGBA* deviceOutput = nullptr;
    trans::ColumnData* deviceColumns = nullptr;
    if (!cudaCheck(cudaMalloc(reinterpret_cast<void**>(&deviceOutput), byteCount),
                   "transmittance cudaMalloc output") ||
        !cudaCheck(cudaMalloc(reinterpret_cast<void**>(&deviceColumns), columnBytes),
                   "transmittance cudaMalloc physical column LUT")) {
        if (deviceOutput) cudaFree(deviceOutput);
        if (deviceColumns) cudaFree(deviceColumns);
        return false;
    }

    const dim3 block(16, 16);
    const dim3 grid(
        (trans::WIDTH + block.x - 1) / block.x,
        (trans::HEIGHT + block.y - 1) / block.y);

    trans::bakeLUT<<<grid, block>>>(deviceOutput, deviceColumns);
    if (!cudaCheck(cudaGetLastError(), "transmittance kernel launch") ||
        !cudaCheck(cudaDeviceSynchronize(), "transmittance kernel execution")) {
        cudaFree(deviceColumns);
        cudaFree(deviceOutput);
        return false;
    }

    std::vector<trans::RGBA> hostOutput(pixelCount);
    const bool copied = cudaCheck(
        cudaMemcpy(hostOutput.data(), deviceOutput, byteCount,
                   cudaMemcpyDeviceToHost),
        "transmittance cudaMemcpy");
    cudaFree(deviceOutput);
    if (!copied) {
        cudaFree(deviceColumns);
        return false;
    }

    std::ofstream out(outputPath, std::ios::binary);
    if (!out) {
        std::cerr << "Cannot open transmittance output: " << outputPath << '\n';
        cudaFree(deviceColumns);
        return false;
    }

    for (const auto& p : hostOutput) {
        trans::writeFloat32LE(out, p.r);
        trans::writeFloat32LE(out, p.g);
        trans::writeFloat32LE(out, p.b);
        trans::writeFloat32LE(out, p.a);
    }
    out.close();
    if (!out) {
        std::cerr << "Failed writing transmittance LUT.\n";
        cudaFree(deviceColumns);
        return false;
    }

    std::cout << "\n[1/3] Full-spectrum transmittance Sigma LUT baked:\n"
              << "  File: " << outputPath << '\n'
              << "  Size: " << trans::WIDTH << 'x' << trans::HEIGHT
              << " RGBA32F, " << byteCount << " bytes\n"
              << "  RGB = -ln(T_RGB), where T(lambda) is integrated first\n"
              << "  Reference = D65 SPD + CIE 1931 2-degree observer\n"
              << "  A   = Mie Sigma = betaM * integrated Mie density column\n"
              << "  Ozone-free output; physical ozone column is retained in a temporary GPU LUT for spectral MS.\n"
              << "  Earth interior: skipped; far-side air: integrated (always)\n"
              << "  Column integration steps total per ray: " << trans::STEPS << '\n';

    trans::printSample(hostOutput, trans::WIDTH - 1, 0);
    trans::printSample(hostOutput, 0, 0);
    trans::printSample(hostOutput, trans::WIDTH / 2, 0);
    trans::printSample(hostOutput, trans::WIDTH - 1, trans::HEIGHT - 1);

    *outDeviceColumns = deviceColumns;
    return true;
}

static bool bakeOzoneSigma(
    const char* outputPath,
    const trans::ColumnData* deviceColumnLut,
    double ozoneColumnScale)
{
    constexpr size_t pixelCount = size_t(trans::WIDTH) * trans::HEIGHT;
    constexpr size_t byteCount = pixelCount * sizeof(trans::RGBA);
    trans::RGBA* deviceOutput = nullptr;
    if (!cudaCheck(cudaMalloc(reinterpret_cast<void**>(&deviceOutput), byteCount),
                   "ozone Sigma cudaMalloc")) return false;

    const dim3 block(16, 16);
    const dim3 grid((trans::WIDTH + block.x - 1) / block.x,
                    (trans::HEIGHT + block.y - 1) / block.y);
    trans::bakeOzoneSigmaLUT<<<grid, block>>>(
        deviceOutput, deviceColumnLut, ozoneColumnScale);
    if (!cudaCheck(cudaGetLastError(), "ozone Sigma kernel launch") ||
        !cudaCheck(cudaDeviceSynchronize(), "ozone Sigma kernel execution")) {
        cudaFree(deviceOutput);
        return false;
    }

    std::vector<trans::RGBA> hostOutput(pixelCount);
    const bool copied = cudaCheck(cudaMemcpy(hostOutput.data(), deviceOutput,
        byteCount, cudaMemcpyDeviceToHost), "ozone Sigma download");
    cudaFree(deviceOutput);
    if (!copied) return false;

    // Keep the existing RGBA32F little-endian file contract.
    std::ofstream out(outputPath, std::ios::binary);
    if (!out) {
        std::cerr << "Cannot open ozone Sigma output: " << outputPath << '\n';
        return false;
    }
    for (const auto& p : hostOutput) {
        trans::writeFloat32LE(out, p.r);
        trans::writeFloat32LE(out, p.g);
        trans::writeFloat32LE(out, p.b);
        trans::writeFloat32LE(out, p.a);
    }
    out.close();
    if (!out) {
        std::cerr << "Failed writing ozone Sigma LUT.\n";
        return false;
    }

    std::cout << "\n[2/3] Full-spectrum ozone transmittance Sigma LUT baked:\n"
              << "  File: " << outputPath << '\n'
              << "  Size: " << trans::WIDTH << 'x' << trans::HEIGHT
              << " RGBA32F, " << byteCount << " bytes\n"
              << "  RGB = -ln(weighted full-spectrum ozone T_RGB), A = 1\n"
              << "  401 wavelengths at default settings, no PAVA.\n"
              << "  Same ozone column and skip-Earth geometry as the MS bake.\n";
    return true;
}

static bool bakeMultiScattering(
    const char* outputPath,
    const trans::ColumnData* deviceColumnLut,
    double ozoneColumnScale) {

    const size_t pixelCount = size_t(MS_WIDTH) * size_t(MS_HEIGHT);
    const size_t outputBytes = pixelCount * sizeof(grafun_ms::Pixel);
    const size_t accumBytes = pixelCount * sizeof(grafun_ms::MSAccum);

    grafun_ms::Pixel* deviceOutput = nullptr;
    grafun_ms::MSAccum* deviceAccum = nullptr;
    if (!cudaCheck(cudaMalloc(reinterpret_cast<void**>(&deviceOutput), outputBytes),
                   "MS cudaMalloc output") ||
        !cudaCheck(cudaMalloc(reinterpret_cast<void**>(&deviceAccum), accumBytes),
                   "MS cudaMalloc spectral accumulator")) {
        if (deviceOutput) cudaFree(deviceOutput);
        if (deviceAccum) cudaFree(deviceAccum);
        return false;
    }

    if (!cudaCheck(cudaMemset(deviceAccum, 0, accumBytes),
                   "MS spectral accumulator clear")) {
        cudaFree(deviceAccum);
        cudaFree(deviceOutput);
        return false;
    }

    const dim3 block(8, 8);
    const dim3 grid(
        (MS_WIDTH + block.x - 1) / block.x,
        (MS_HEIGHT + block.y - 1) / block.y
    );

    std::cout << "\n[3/3] Baking full-spectrum H2020 multiple scattering...\n"
              << "  Wavelength passes: " << trans::SPECTRAL_COUNT << '\n'
              << "  Ozone vertical column: "
              << (ozoneColumnScale * grafun_ms::OZONE_PROFILE_INTEGRAL_KM /
                  grafun_ms::MOLECULES_PER_CM2_PER_DU)
              << " DU\n";

    // One wavelength per pass. Each pass computes L2(lambda), f_ms(lambda)
    // and Psi_ms(lambda) independently, then accumulates weighted XYZ.
    // Sequential default-stream launches make per-pixel accumulation race-free.
    for (int k = 0; k < trans::SPECTRAL_COUNT; ++k) {
        grafun_ms::integrateH2020SpectralWavelength<<<grid, block>>>(
            deviceAccum, deviceColumnLut, k, ozoneColumnScale);
        if (!cudaCheck(cudaGetLastError(), "MS spectral kernel launch")) {
            cudaFree(deviceAccum);
            cudaFree(deviceOutput);
            return false;
        }
        if ((k % 40) == 0 || k == trans::SPECTRAL_COUNT - 1) {
            if (!cudaCheck(cudaDeviceSynchronize(),
                           "MS spectral progress synchronization")) {
                cudaFree(deviceAccum);
                cudaFree(deviceOutput);
                return false;
            }
            const int wavelength = SPECTRAL_MIN_NM +
                                   k * SPECTRAL_STEP_NM;
            std::cout << "  Completed through " << wavelength << " nm\n";
        }
    }

    if (!cudaCheck(cudaDeviceSynchronize(), "MS spectral kernel execution")) {
        cudaFree(deviceAccum);
        cudaFree(deviceOutput);
        return false;
    }

    grafun_ms::finalizeH2020Spectral<<<grid, block>>>(deviceOutput, deviceAccum);
    if (!cudaCheck(cudaGetLastError(), "MS spectral RGB conversion launch") ||
        !cudaCheck(cudaDeviceSynchronize(), "MS spectral RGB conversion")) {
        cudaFree(deviceAccum);
        cudaFree(deviceOutput);
        return false;
    }

    std::vector<grafun_ms::Pixel> hostOutput(pixelCount);
    const bool copied = cudaCheck(
        cudaMemcpy(hostOutput.data(), deviceOutput, outputBytes,
                   cudaMemcpyDeviceToHost),
        "MS cudaMemcpy output");

    cudaFree(deviceAccum);
    cudaFree(deviceOutput);
    if (!copied) return false;

    FILE* file = std::fopen(outputPath, "wb");
    if (!file) {
        std::cerr << "Cannot open multiple-scattering output: "
                  << outputPath << '\n';
        return false;
    }

    const size_t written = std::fwrite(
        hostOutput.data(), sizeof(grafun_ms::Pixel), pixelCount, file);
    std::fclose(file);

    if (written != pixelCount) {
        std::cerr << "Failed writing complete multiple-scattering LUT.\n";
        return false;
    }

    std::cout << "\n[3/3] Full-spectrum H2020 multiple-scattering LUT baked:\n"
              << "  File: " << outputPath << '\n'
              << "  Size: " << MS_WIDTH << 'x' << MS_HEIGHT
              << " RGBA32F, " << outputBytes << " bytes\n"
              << "  RGB = D65/CIE-integrated Psi_ms(lambda)\n"
              << "        Psi_ms(lambda) = L2(lambda)/(1-f_ms(lambda))\n"
              << "  Each wavelength is solved before spectral XYZ integration.\n"
              << "  Ozone: spectral cross-section + triangular 10..40 km profile.\n"
              << "  Solar/view transmittance uses the shared physical column LUT.\n"
              << "  Ozone affects extinction only; it never scatters.\n"
              << "  A = 1 - D65-Y-weighted mean(f_ms), diagnostic only.\n"
              << "  Rayleigh beta(lambda)=0.013558*(550/lambda)^4 km^-1\n"
              << "  Mie extinction: " << grafun_ms::BETA_M_EXT
              << " km^-1, SSA=" << grafun_ms::MIE_SSA
              << ", g=" << grafun_ms::MIE_G << '\n'
              << "  Directions=" << MS_DIRECTIONS
              << ", ray steps=" << MS_RAY_STEPS
              << ", column-LUT steps=" << trans::STEPS << '\n'
              << "  Solar disk visibility: spherical-cap overlap, SUN_SIZE="
              << SUN_SIZE << "\n";

    return true;
}

int main(int argc, char** argv) {
    const char* transPath = (argc > 1) ? argv[1] : "transmittance.bin";
    const char* multiPath = (argc > 2) ? argv[2] : "multiscattering_L2_to_LN.bin";
    const char* ozoneSigmaPath = (argc > 7) ? argv[7] : "ozone_sigma_v3.bin";

    const std::string exeDir = executableDirectory(argv[0]);
    const std::string ozoneName =
        (argc > 3) ? std::string(argv[3]) : std::string("ozone_xs_223K.txt");
    const std::string d65Name =
        (argc > 4) ? std::string(argv[4]) : std::string("cie_d65.csv");
    const std::string cieName =
        (argc > 5) ? std::string(argv[5]) : std::string("CIE_xyz_1931_2deg.csv");

    double verticalDU = 285.0;
    if (argc > 6) {
        char* end = nullptr;
        errno = 0;
        verticalDU = std::strtod(argv[6], &end);
        if (errno != 0 || end == argv[6] || *end != '\0' ||
            !(verticalDU > 0.0) || !std::isfinite(verticalDU)) {
            std::cerr << "Invalid vertical ozone column DU: " << argv[6] << '\n';
            return 1;
        }
    }

    const auto resolveInput = [&](const std::string& name) {
        if (name.find(':') != std::string::npos ||
            (!name.empty() && (name[0] == '\\' || name[0] == '/')))
            return name;
        return joinPath(exeDir, name);
    };

    std::string ozonePath = resolveInput(ozoneName);
    if (!std::ifstream(ozonePath).good() && argc <= 3) {
        // Also accept the original Bremen 4-column 223 K / 100 mbar file.
        const std::string rawFallback = resolveInput("o3_223l.dat");
        if (std::ifstream(rawFallback).good()) ozonePath = rawFallback;
    }
    const std::string d65Path = resolveInput(d65Name);
    std::string ciePath = resolveInput(cieName);
    if (!std::ifstream(ciePath).good() && argc <= 5) {
        const std::string fallback = resolveInput("cie1931_2deg.csv");
        if (std::ifstream(fallback).good()) ciePath = fallback;
    }

    std::vector<trans::SpectralSample> hostSpectrum;
    double baseLinearRGB[3] = {0.0, 0.0, 0.0};
    double baseY = 0.0;
    if (!trans::prepareSpectrum(
            ozonePath, d65Path, ciePath,
            hostSpectrum, baseLinearRGB, baseY))
        return 1;

    int deviceCount = 0;
    if (!cudaCheck(cudaGetDeviceCount(&deviceCount), "cudaGetDeviceCount") ||
        deviceCount == 0) {
        std::cerr << "No CUDA device found.\n";
        return 1;
    }

    cudaDeviceProp prop{};
    if (!cudaCheck(cudaGetDeviceProperties(&prop, 0), "cudaGetDeviceProperties"))
        return 1;

    double positiveBaseRGB[3] = {0.0, 0.0, 0.0};
    for (const auto& sample : hostSpectrum) {
        positiveBaseRGB[0] += sample.positiveR;
        positiveBaseRGB[1] += sample.positiveG;
        positiveBaseRGB[2] += sample.positiveB;
    }
    if (!cudaCheck(
            cudaMemcpyToSymbol(trans::deviceSpectrum, hostSpectrum.data(),
                sizeof(trans::SpectralSample) * trans::SPECTRAL_COUNT),
            "upload full-spectrum atmosphere table") ||
        !cudaCheck(
            cudaMemcpyToSymbol(trans::deviceBaseLinearRGB, baseLinearRGB,
                sizeof(baseLinearRGB)),
            "upload D65 reference linear RGB") ||
        !cudaCheck(
            cudaMemcpyToSymbol(trans::deviceBasePositiveRGB, positiveBaseRGB,
                sizeof(positiveBaseRGB)),
            "upload positive ozone RGB spectral reference") ||
        !cudaCheck(
            cudaMemcpyToSymbol(trans::deviceBaseY, &baseY, sizeof(baseY)),
            "upload D65 reference Y")) {
        return 1;
    }

    const double ozoneColumnScale =
        (verticalDU / grafun_ms::OZONE_PROFILE_INTEGRAL_KM) *
        grafun_ms::MOLECULES_PER_CM2_PER_DU;

    std::cout << "GPU: " << prop.name
              << " (Compute " << prop.major << '.' << prop.minor << ")\n"
              << "Spectral atmosphere inputs:\n"
              << "  Ozone cross section: " << ozonePath << '\n'
              << "  D65: " << d65Path << '\n'
              << "  CIE: " << ciePath << '\n'
              << "  Vertical ozone column: " << verticalDU << " DU\n"
              << "  Output order: transmittance -> ozone_sigma_v3 -> multiscattering\n"
              << "  Spectral samples: " << trans::SPECTRAL_COUNT << '\n'
              << "Shared atmosphere parameters:\n"
              << "  Rayleigh beta(550 nm) = " << atmosphere_params::betaRayleigh(1)
              << " km^-1\n"
              << "  Mie extinction = " << atmosphere_params::BETA_M_EXTINCTION
              << " km^-1, SSA = " << atmosphere_params::MIE_SSA
              << ", G = " << atmosphere_params::MIE_G << '\n'
              << "  Rayleigh scale height = " << atmosphere_params::H_RAYLEIGH
              << " km, Mie scale height = " << atmosphere_params::H_MIE << " km\n";

    trans::ColumnData* deviceColumnLut = nullptr;
    if (!bakeTransmittance(transPath, &deviceColumnLut))
        return 1;

    // Stage 2 always runs before multi-scattering, as requested.
    if (!bakeOzoneSigma(ozoneSigmaPath, deviceColumnLut, ozoneColumnScale)) {
        cudaFree(deviceColumnLut);
        return 1;
    }

    // Stage 3 keeps the original H2020 wavelength-by-wavelength solver.
    const bool msSucceeded = bakeMultiScattering(
        multiPath, deviceColumnLut, ozoneColumnScale);
    cudaFree(deviceColumnLut);
    if (!msSucceeded)
        return 1;

    std::cout << "\nGrafun LUTs baked successfully.\n"
              << "Transmittance: full-spectrum T(lambda) -> D65/CIE linear RGB -> -ln(T_RGB).\n"
              << "Transmittance alpha: independent Mie Sigma.\n"
              << "Multi-scattering: full-spectrum Hillaire 2020 L2/f_ms/Psi_ms per wavelength, then D65/CIE RGB.\n"
              << "Ozone: wavelength-dependent absorption cross section; ozone never scatters.\n"
              << "Ozone Sigma: computed as LUT stage 2 using the same DU as MS.\n"
              << "Effective RGB Sigma endpoint differencing remains an approximation.\n";
    return 0;
}
