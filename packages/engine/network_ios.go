//go:build ios && cgo

package engine

/*
#cgo LDFLAGS: -lresolv
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <resolv.h>
#include <string.h>

// Capture before NEPacketTunnelProvider publishes its virtual DNS settings.
// Never expose or persist the underlying network's resolver addresses.
static int nova_resolvers(char out[][INET6_ADDRSTRLEN], int limit) {
 struct __res_state state;
 memset(&state, 0, sizeof(state));
 if (res_ninit(&state) != 0) return 0;
 union res_sockaddr_union addrs[MAXNS];
 memset(addrs, 0, sizeof(addrs));
 int count=res_getservers(&state, addrs, MAXNS), used=0;
 for(int i=0; i<count && i<MAXNS && used<limit; i++) {
   const struct sockaddr *sa=(const struct sockaddr *)&addrs[i];
   const void *addr=NULL;
   if (sa->sa_family==AF_INET) addr=&((const struct sockaddr_in *)sa)->sin_addr;
   if (sa->sa_family==AF_INET6) addr=&((const struct sockaddr_in6 *)sa)->sin6_addr;
   if (addr && inet_ntop(sa->sa_family,addr,out[used],INET6_ADDRSTRLEN)) used++;
 }
 res_ndestroy(&state);
 return used;
}
*/
import "C"

import "net/netip"

func init() {
	readNetworkDNS = func() []netip.Addr {
		var addrs [3][C.INET6_ADDRSTRLEN]C.char
		count := int(C.nova_resolvers(&addrs[0], C.int(len(addrs))))
		var servers []netip.Addr
		for i := 0; i < count; i++ {
			a, err := netip.ParseAddr(C.GoString(&addrs[i][0]))
			if err == nil && a.IsGlobalUnicast() && !a.Is4In6() {
				servers = append(servers, a)
			}
		}
		return servers
	}
}
