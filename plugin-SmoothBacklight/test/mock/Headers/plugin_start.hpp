#pragma once
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include <unistd.h>
#include <atomic>
#include <mach/mach_time.h>
#define arrsize(a) (sizeof(a)/sizeof((a)[0]))
#define SYSLOG(m, f, ...) printf("[%s] " f "\n", m, ##__VA_ARGS__)
#define ADDPR(x) x
#define xStringify(x) #x
typedef uint64_t mach_vm_address_t; typedef int kern_return_t;


#include <mach/kmod.h>
#undef KMOD_EXPLICIT_DECL
#define KMOD_EXPLICIT_DECL(a,b,c,d) int kmod_dummy;
#undef __APPLE_CC__
#define __APPLE_CC__ 1
struct KernelPatcher { enum class Error { NoError }; void clearError(){} Error getError(){return Error::NoError;}
 int routeBlock(mach_vm_address_t f,const uint8_t*o,size_t n){memcpy((void*)f,o,n);return 0;} };
enum class KernelVersion { Tahoe }; static int parseModuleVersion(const char*){return 100;}
struct LiluAPI { enum { AllowNormal=1 }; typedef void (*cb)(void*,KernelPatcher&,size_t,mach_vm_address_t,size_t); cb saved; void onKextLoadForce(void*,size_t,cb c,void*){saved=c;} };
static LiluAPI lilu;
struct PluginConfiguration { const char*p; size_t v; uint32_t r; const char**a; size_t an; const char**b; size_t bn; const char**c; size_t cn; KernelVersion mi,ma; void(*start)(); };
typedef pthread_mutex_t IOLock; static IOLock*IOLockAlloc(){auto l=new IOLock;pthread_mutex_init(l,0);return l;}
static void IOLockLock(IOLock*l){pthread_mutex_lock(l);} static void IOLockUnlock(IOLock*l){pthread_mutex_unlock(l);}
struct IORegistryEntry { static IORegistryEntry*getRegistryRoot(){static IORegistryEntry e;return &e;} void setProperty(const char*,uint64_t,int=0){} void setProperty(const char*,void*,unsigned long){} };
typedef void*thread_call_param_t; typedef void(*tcf)(void*,void*);
struct TC { tcf f; pthread_mutex_t m; pthread_cond_t c; bool pending; uint64_t when; }; typedef TC*thread_call_t;
enum { kMillisecondScale=1000000 };
static uint64_t now(){return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);}
static void clock_interval_to_deadline(uint32_t i,uint32_t s,uint64_t*d){*d=now()+(uint64_t)i*s;}
// Several workers: like the kernel, the same call may run twice in parallel.
static void*worker(void*x){auto t=(TC*)x;for(;;){pthread_mutex_lock(&t->m);while(!t->pending||now()<t->when){pthread_mutex_unlock(&t->m);usleep(200);pthread_mutex_lock(&t->m);}t->pending=false;pthread_mutex_unlock(&t->m);t->f(0,0);}}
static TC*thread_call_allocate(tcf f,void*){auto t=new TC{f,{},{},false,0};pthread_mutex_init(&t->m,0);for(int i=0;i<3;i++){pthread_t p;pthread_create(&p,0,worker,t);}return t;}
static void thread_call_enter_delayed(TC*t,uint64_t d){pthread_mutex_lock(&t->m);t->pending=true;t->when=d;pthread_mutex_unlock(&t->m);}
static void thread_call_enter(TC*t){thread_call_enter_delayed(t,0);}
static void absolutetime_to_nanoseconds(uint64_t a,uint64_t*n){static mach_timebase_info_data_t t;if(!t.denom)mach_timebase_info(&t);*n=a*t.numer/t.denom;}
