vec3 projectAndDivide(mat4 projectionMatrix, vec3 position){
  vec4 homPos = projectionMatrix * vec4(position, 1.0);
  return homPos.xyz / homPos.w;
}
  vec3 pixel_to_world(sampler2D depthtex,vec2 texcoord)
  {
    float depth = texture(depthtex, texcoord).r;
	vec3 NDCPos = vec3(texcoord.xy, depth) * 2.0 - 1.0;
vec3 viewPos = projectAndDivide(gbufferProjectionInverse, NDCPos);
vec3 feetPlayerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
return feetPlayerPos;
  }
  vec3 rotateVectorAroundAxisSC(vec3 v, vec3 axis, float s, float c) {
    float oc = 1.0 - c;
    return vec3(
        (oc * axis.x * axis.x + c) * v.x + (oc * axis.x * axis.y - axis.z * s) * v.y + (oc * axis.x * axis.y + axis.y * s) * v.z,
        (oc * axis.x * axis.y + axis.z * s) * v.x + (oc * axis.y * axis.y + c) * v.y + (oc * axis.y * axis.z - axis.x * s) * v.z,
        (oc * axis.x * axis.z - axis.y * s) * v.x + (oc * axis.y * axis.z + axis.x * s) * v.y + (oc * axis.z * axis.z + c) * v.z
    );
  }
  vec3 rotateVectorAroundAxis(vec3 v, vec3 axis, float angle) {
    return rotateVectorAroundAxisSC(v, axis, sin(angle), cos(angle));
  }
    float E(vec3 m)
    {
      float Er=0.213;
      float Eg=0.715;
      float Eb=0.072;
      return Er*m.r+Eg*m.g+Eb*m.b;
    }
float kt=1;
// Flat coordinates and bent positions are relative to the same camera.
// Avoid subtracting Earth-sized radii to recover sub-block height changes.
// Some drivers approximate sin/atan to fixed absolute precision. At
// planetary radii even a small angular error becomes visible in TAA.
float gfSinc(float x)
{
    if (x > 0.3) return sin(x) / x;
    float u = x*x;
    return 1.0 + u * (-1.0/6.0 + u * (1.0/120.0 - u/5040.0));
}

vec3 gfBendAt(vec3 p, float cameraY)
{
    float d = length(p.xz);
    float angle = d / MC_r;
    float radius = MC_r + ((cameraY - MC_sealevel) + p.y);
    float halfSine = 0.5 * angle * gfSinc(0.5 * angle);
    float sinc = gfSinc(angle);
    vec3 q = p;
    q.xz *= (radius / MC_r) * sinc;
    q.y -= 2.0 * radius * halfSine * halfSine;
    return q;
}

vec4 spherical_mapping(vec4 p)
{
    if (length(p.xz) > 0.5 * PI * MC_r)
        return vec4(p.x, -10000.0 - cameraPosition.y, p.z, 1.0);
    return vec4(gfBendAt(p.xyz, cameraPosition.y), 1.0);
}

float gfRadialHeight(vec3 q)
{
    float vertical = gfGeometryRadius + q.y;
    // Rationalize sqrt(vertical^2 + horizontal^2) - vertical.
    float h2 = dot(q.xz, q.xz);
    if (vertical < 0.0) return length(vec2(sqrt(h2), vertical)) - gfGeometryRadius;
    return q.y + h2 / max(sqrt(vertical * vertical + h2) + vertical, 1e-8);
}

vec3 spherical_unmapping(vec3 q)
{
    float h = length(q.xz);
    float vertical = gfGeometryRadius + q.y;
    float scale;
    if (h < 0.25 * vertical) {
        float t = h / vertical;
        float u = t*t;
        float ratio = 1.0 + u * (-1.0/3.0 + u * (1.0/5.0 + u * (-1.0/7.0
                    + u * (1.0/9.0 - u/11.0))));
        scale = (MC_r / vertical) * ratio;
    } else {
        scale = MC_r * atan(h, vertical) / max(h, 1e-8);
    }
    return vec3(q.x * scale, gfRadialHeight(q), q.z * scale);
}

vec3 gfLocalUp(vec3 q)
{
    return normalize(vec3(q.x, gfGeometryRadius + q.y, q.z));
}

// Inverse transpose of the bend Jacobian. The radial and azimuthal
// horizontal tangents stretch by r/R and (r/R)*sinc(angle), respectively.
vec3 gfBendCovector(vec3 p, vec3 n)
{
    float d = length(p.xz);
    float angle = d / MC_r;
    float radius = MC_r + (cameraPosition.y - MC_sealevel + p.y);
    vec2 axis = p.xz / max(d, 1e-12);
    float sinc = gfSinc(angle);
    float sn = angle * sinc, cs = cos(angle);
    float invSinc = 1.0 / max(sinc, 1e-8);
    vec2 tangent = n.xz * (MC_r / radius);
    float along = dot(tangent, axis);
    vec2 xz = tangent * invSinc + axis * (along * (cs - invSinc) + n.y * sn);
    return vec3(xz.x, n.y * cs - along * sn, xz.y);
}

vec3 gfBendNormal(vec3 p, vec3 normal)
{
    if (dot(normal,normal) < 1e-12) return normal;
    return normalize(gfBendCovector(p, normal));
}

        vec3 screenxyz_to_worldxyz(vec4 p)
        {
vec4 NDC_Pos=p*2-1;
	vec4 view_dir=gbufferProjectionInverse*NDC_Pos;
	view_dir.xyz/=view_dir.w;
	vec3 pixel_view=normalize(view_dir.xyz);
		vec3 pixel_world=mat3(gbufferModelViewInverse)*pixel_view;
return pixel_world;
        }
  
