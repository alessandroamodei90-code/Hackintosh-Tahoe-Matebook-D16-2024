// Runs the real code (passo.hpp) on the real CoreBrightness page and on the whole loaded shared cache.
// Build: clang++ -std=c++17 -O1 test.cpp -o test. With the kext already active the first check fails: the byte is 0.
#include "../passo.hpp"
#include <cstdio>
#include <cstring>
#include <vector>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach/mach.h>
extern "C" const void *_dyld_get_shared_cache_range(size_t *);
static int errori; static void v(bool ok,const char*s){ printf("%s %s\n",ok?"ok    ":"FAILED",s); errori+=!ok; }
int main(){
 dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness",RTLD_NOW);
 const uint8_t*pag=nullptr; int n=0;
 for(uint32_t i=0;i<_dyld_image_count();i++){ if(!strstr(_dyld_get_image_name(i),"/CoreBrightness"))continue; unsigned long z=0; auto t=getsectiondata((const mach_header_64*)_dyld_get_image_header(i),"__TEXT","__text",&z); for(auto p=(const uint8_t*)((uintptr_t)t&~0xfffUL);p<t+z;p+=0x1000) if(p>=t&&Passo::trova(p,0x1000)){pag=p;n++;} }
 v(n==1,"CoreBrightness: exactly one page recognised"); if(!pag)return 1;
 std::vector<uint8_t> c(pag,pag+0x1000),o=c; uint8_t*b=Passo::trova(c.data(),c.size()); v(b&&*b==1,"finds the byte, value 1"); *b=0;
 int d=0; for(size_t i=0;i<c.size();i++) d+=c[i]!=o[i]; v(d==1&&c[0xf03]==0,"changes one byte only, the right one"); v(!Passo::trova(c.data(),c.size()),"second time: does nothing");
 for(size_t l:{0,1,0xf00,0xf0e}) v(!Passo::trova(o.data(),l),"page too short: does not read past it"); v(Passo::trova(o.data(),0xf0f),"exact minimum length"); v(!Passo::trova(nullptr,0x1000),"null pointer");
 std::vector<uint8_t> g(0x4000,0x90); memcpy(&g[0x2000],o.data(),0x1000); v(Passo::trova(g.data(),g.size())==&g[0x2f03],"block of several pages");
 for(size_t i=0;i<sizeof Passo::Atteso;i++){ auto x=o; x[0xf00+i]^=1; if(Passo::trova(x.data(),x.size())) v(false,"accepts a different byte"); } v(true,"rejects every one-byte variant");
 size_t L=0; auto s=(const uint8_t*)_dyld_get_shared_cache_range(&L); long tot=0,let=0; mach_vm_address_t a=(mach_vm_address_t)s; 
 while(a<(mach_vm_address_t)s+L){ vm_address_t q=a; vm_size_t z=0; vm_region_submap_info_data_64_t inf; mach_msg_type_number_t k=VM_REGION_SUBMAP_INFO_COUNT_64; natural_t dep=9; if(vm_region_recurse_64(mach_task_self(),&q,&z,&dep,(vm_region_recurse_info_t)&inf,&k)||q>=(mach_vm_address_t)s+L)break; if((inf.protection&5)==5) for(vm_address_t p=q;p<q+z;p+=0x1000){ tot+=Passo::trova((void*)p,0x1000)!=nullptr; let++; } a=q+z; }
 printf("       code pages checked: %ld\n",let); v(let>10000&&tot==1,"unique in the whole shared cache");
 printf("errors %d\n",errori); return errori!=0; }
