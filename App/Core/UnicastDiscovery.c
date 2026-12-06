/* SPDX-License-Identifier: AGPL-3.0-only
 * Bounded Wi-Fi unicast search avoids Apple's restricted multicast entitlement.
 * Uses Chiaki's existing protocol formatter and response parser.
 */
#include "TPPlayCore.h"
#include <chiaki/discovery.h>
#include <ifaddrs.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <sys/select.h>
#include <string.h>
#include <time.h>

/* This exported upstream parser is implemented in discovery.c but omitted from
 * discovery.h in the pinned baseline. Keep its declaration at this adapter. */
extern ChiakiErrorCode chiaki_discovery_srch_response_parse(ChiakiDiscoveryHost *,
 struct sockaddr *, char *, size_t, char *, size_t);

void relay_discover_unicast(TPPlayDiscoveryCallback callback,void *context) {
 struct ifaddrs *interfaces=NULL;
 if(getifaddrs(&interfaces))return;
 uint32_t local=0,mask=0;
 for(struct ifaddrs *i=interfaces;i;i=i->ifa_next){
  if(i->ifa_addr && i->ifa_netmask && i->ifa_addr->sa_family==AF_INET && !strcmp(i->ifa_name,"en0")){
   local=ntohl(((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr);
   mask=ntohl(((struct sockaddr_in *)i->ifa_netmask)->sin_addr.s_addr);break;
  }
 }
 freeifaddrs(interfaces);if(!local)return;
 int fd=socket(AF_INET,SOCK_DGRAM,0);if(fd<0)return;
 struct sockaddr_in bind_addr={0};bind_addr.sin_len=sizeof(bind_addr);bind_addr.sin_family=AF_INET;
 if(bind(fd,(struct sockaddr *)&bind_addr,sizeof(bind_addr))){close(fd);return;}
 ChiakiDiscoveryPacket packet={0};packet.cmd=CHIAKI_DISCOVERY_CMD_SRCH;
 packet.protocol_version=CHIAKI_DISCOVERY_PROTOCOL_VERSION_PS5;
 char request[128];int size=chiaki_discovery_packet_fmt(request,sizeof(request),&packet);
 if(size<0){close(fd);return;}
 uint32_t base=local & 0xffffff00u;
 for(uint32_t n=1;n<255;n++){
  uint32_t candidate=base+n;
  if(candidate==local || (candidate&mask)!=(local&mask) || candidate==(local|~mask))continue;
  struct sockaddr_in dst={0};dst.sin_len=sizeof(dst);dst.sin_family=AF_INET;
  dst.sin_port=htons(CHIAKI_DISCOVERY_PORT_PS5);dst.sin_addr.s_addr=htonl(candidate);
  sendto(fd,request,(size_t)size,0,(struct sockaddr *)&dst,sizeof(dst));
  usleep(1000);
 }
 struct timespec start,now;clock_gettime(CLOCK_MONOTONIC,&start);
 while(1){
  clock_gettime(CLOCK_MONOTONIC,&now);if(now.tv_sec-start.tv_sec>=3)break;
  fd_set set;FD_ZERO(&set);FD_SET(fd,&set);struct timeval timeout={0,200000};
  if(select(fd+1,&set,NULL,NULL,&timeout)<=0)continue;
  char buf[2048],address[64];struct sockaddr_storage from;socklen_t len=sizeof(from);
  ssize_t count=recvfrom(fd,buf,sizeof(buf)-1,0,(struct sockaddr *)&from,&len);
  if(count<=0)continue;buf[count]=0;
  ChiakiDiscoveryHost source={0};
  if(chiaki_discovery_srch_response_parse(&source,(struct sockaddr *)&from,address,sizeof(address),buf,(size_t)count))continue;
  if(!source.system_version || !source.host_id || !chiaki_discovery_host_is_ps5(&source))continue;
  TPPlayHost host={0};host.state=(TPPlayHostState)source.state;host.address=address;
  host.name=source.host_name;host.identifier=source.host_id;host.is_ps5=true;
  host.target=(int)chiaki_discovery_host_system_version_target(&source);
  callback(&host,1,context);
 }
 close(fd);
}
