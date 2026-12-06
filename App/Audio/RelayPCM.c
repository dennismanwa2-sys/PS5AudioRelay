#include "RelayPCM.h"
#include <string.h>
#include <stdlib.h>
#define CAP (48000 * 2)
void relay_pcm_target(RelayPCM *p, unsigned ms, bool adaptive) {
 if(ms < 40) ms=40;
 if(ms > 250) ms=250;
 p->target=p->rate*p->channels*ms/1000;
 p->adaptive=adaptive;
}
void relay_pcm_init(RelayPCM *p, size_t channels, size_t rate, unsigned ms, bool adaptive) {
 free(p->samples);
 memset(p,0,sizeof(*p));
 p->samples=calloc(CAP,sizeof(int16_t));
 p->channels=channels; p->rate=rate; p->buffering=true;
 relay_pcm_target(p,ms,adaptive);
}
void relay_pcm_fini(RelayPCM *p){free(p->samples);p->samples=NULL;p->count=0;}
void relay_pcm_push(RelayPCM *p, const int16_t *s, size_t n) {
 if(!p->channels || !p->samples || !s) return;
 n-=n%p->channels; p->received+=n;
 /* Limit stale sound to target + 60ms, preserving complete stereo frames. */
 size_t limit=p->target+p->rate*p->channels*60/1000;
 if(limit>CAP)limit=CAP;
 if(n>limit){p->dropped+=n-limit;s+=n-limit;n=limit;}
 if(p->count+n>limit){size_t drop=p->count+n-limit;p->read=(p->read+drop)%CAP;p->count-=drop;p->dropped+=drop;}
 size_t w=(p->read+p->count)%CAP, first=n<CAP-w?n:CAP-w;
 memcpy(p->samples+w,s,first*sizeof(*s));
 memcpy(p->samples,s+first,(n-first)*sizeof(*s)); p->count+=n;
}
bool relay_pcm_pull(RelayPCM *p,int16_t *out,size_t n) {
 if(p->buffering && p->count>=p->target)p->buffering=false;
 if(!p->buffering && p->count<n){
  p->underruns++;p->buffering=true;
  if(p->adaptive){unsigned ms=(unsigned)(p->target*1000/(p->rate*p->channels));relay_pcm_target(p,ms+20,true);}
 }
 if(p->buffering || p->count<n){memset(out,0,n*sizeof(*out));return false;}
 size_t first=n<CAP-p->read?n:CAP-p->read;
 memcpy(out,p->samples+p->read,first*sizeof(*out));
 memcpy(out+first,p->samples,(n-first)*sizeof(*out));
 p->read=(p->read+n)%CAP;p->count-=n;return true;
}
