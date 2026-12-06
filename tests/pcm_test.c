#include "RelayPCM.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
int main(void){
 RelayPCM *p=calloc(1,sizeof(*p));int16_t in[960],out[960];
 for(int i=0;i<960;i++)in[i]=(int16_t)i;
 relay_pcm_init(p,2,48000,80,true);
 for(int i=0;i<7;i++)relay_pcm_push(p,in,960);
 assert(!relay_pcm_pull(p,out,960));assert(p->count==6720);
 relay_pcm_push(p,in,960);assert(relay_pcm_pull(p,out,960));
 for(int i=0;i<960;i++)assert(out[i]==in[i]);
 while(relay_pcm_pull(p,out,960)){}
 assert(p->underruns==1 && p->target==9600);
 for(int i=0;i<10000;i++){relay_pcm_push(p,in,960);if(i%3)relay_pcm_pull(p,out,960);assert(p->count<=p->target+5760);assert(p->count%2==0);}
 assert(p->dropped>0);
 relay_pcm_target(p,999,true);assert(p->target==24000);
 relay_pcm_init(p,2,48000,40,false);
 for(int i=0;i<4;i++)relay_pcm_push(p,in,960);
 for(int i=0;i<4;i++)assert(relay_pcm_pull(p,out,960));
 assert(!relay_pcm_pull(p,out,960));assert(p->target==3840);
 for(int i=0;i<960;i++)assert(out[i]==0);
 relay_pcm_fini(p);free(p);puts("PCM tests passed: prefill, recovery, bounds, wraparound, overflow, stereo alignment, adaptive cap, silence");return 0;
}
