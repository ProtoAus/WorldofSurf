#!/usr/bin/env python3
"""Exercise the renderer's posed-mesh cut. Use an owned --out, not the install."""
import argparse
from pathlib import Path
import subprocess

from test_portals import PREFIX, function

TYPES = r'''
typedef float vec2_t[2], vec4_t[4], vecV_t[4];
typedef unsigned short index_t;
#define MAX_INDICIES 65535
#define BZ_Realloc realloc
#define VectorInterpolate(a,t,b,c) VectorMA(a,t,((vec3_t){b[0]-a[0],b[1]-a[1],b[2]-a[2]}),c)
typedef struct {
 int numvertexes,numindexes;
 index_t *indexes;
 vecV_t *xyz_array,*xyz2_array;
 float xyz_blendw[2];
 vec3_t *normals_array,*snormals_array,*tnormals_array;
 vec2_t *st_array;
} mesh_t;
static mesh_t portalslice;
static int sliceverts,sliceindexes;
'''

TEST = r'''
int main(void) {
 vecV_t pos[3]={{-1,0,0,1},{1,0,0,1},{0,2,0,1}}, next[3]={{-1,0,0,1},{1,0,0,1},{0,2,0,1}};
 vec2_t uv[3]={{0,0},{1,0},{.5f,1}};
 vec3_t n[3]={{0,0,1},{0,0,1},{0,0,1}};
 index_t tri[3]={0,1,2};
 mesh_t original={3,3,tri,pos,next,{.5f,.5f},n,n,n,uv};
 // Both sides of the actual cut must have the original winding and
 // combined area at every depth, including an exact vertex or edge.
 for (int pose=0;pose<2;pose++) for (int step=-32;step<=32;step++) {
  float area=0; next[2][1]=2+pose;
  for(int sign=-1;sign<=1;sign+=2) {
   mesh_t m=original;
   vec4_t p={sign,0,0,sign*step/16.f};
   R_AliasPortalSlice(&m,p);
   assert(m.numindexes<=6 && m.numindexes%3==0);
   for(int i=0;i<m.numindexes;i++) {
    int j=m.indexes[i];assert(j<m.numvertexes);
    float *v=m.xyz_array[j];assert(DotProduct(p,v)+p[3]>=-1e-5f);
    assert(fabsf(v[0]+1-2*m.st_array[j][0])<1e-5f);
    assert(m.normals_array[j][2]==1 && v[3]==1);
   }
   for(int i=0;i<m.numindexes;i+=3) {
    float *a=m.xyz_array[m.indexes[i]],*b=m.xyz_array[m.indexes[i+1]],*c=m.xyz_array[m.indexes[i+2]];
    float cross=(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);
    assert(cross>0);area+=cross*.5f;
   }
  }
  assert(fabsf(area-(2+pose*.5f))<1e-5f);
 }
 puts("PASS 130 complementary pose cuts: winding, area, bounds, UVs and interpolation");
}
'''


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--engine', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--cc', default='gcc')
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=False)
    source = (args.engine / 'engine/gl/gl_alias.c').read_text()
    c = args.out / 'portal_pose.c'
    c.write_text(PREFIX + TYPES + function(source, 'static void R_AliasPortalSlice(') + TEST)
    exe = c.with_suffix('.exe')
    subprocess.run([args.cc, '-std=c11', '-O2', str(c), '-lm', '-o', str(exe)], check=True)
    subprocess.run([str(exe.resolve())], check=True)


if __name__ == '__main__':
    main()
