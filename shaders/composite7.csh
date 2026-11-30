#version 430

// Clear the shared histogram before the current frame is accumulated.
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

layout(r32ui) uniform uimage2D cimage1;

void main()
{
    int bin = int(gl_LocalInvocationID.x);
    imageStore(cimage1, ivec2(bin, 0), uvec4(0u));
}
