@echo off
chcp 65001 >nul
rem MSVC 路径
set MSVC_BIN=C:\Program Files\Microsoft Visual Studio\2022\Preview\VC\Tools\MSVC\14.44.35207\bin\Hostx64\x64
rem CUDA bin，v12.8 以上才能支持 sm_120
set CUDA_BIN=C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v12.8\bin
set PATH=%MSVC_BIN%;%CUDA_BIN%;%PATH%

cd /d "%~dp0"

echo ======================================
echo 开始编译 Grafun_Combined_Atmosphere_LUT_Baker_H2020_FullSpectralTransmittance.cu (RTX50 sm_120)
echo ======================================
nvcc Grafun_Combined_Atmosphere_LUT_Baker_H2020_FullSpectralTransmittance.cu -O3 -arch=sm_120 -o Grafun_Combined_Atmosphere_LUT_Baker_H2020_FullSpectralTransmittance.exe

if %errorlevel% neq 0 (
    echo.
    echo ❌ 编译出错！
    pause
    exit /b
)

echo.
echo ✅ 编译成功，开始运行烘焙
echo ======================================
Grafun_Combined_Atmosphere_LUT_Baker_H2020_FullSpectralTransmittance.exe

echo.
echo ✅ 烘焙完成，transmittance.bin 已经生成在当前文件夹
pause
