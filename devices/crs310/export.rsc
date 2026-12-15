# by RouterOS 7.25.3
# software id = 38MS-04YD
#
# model = CRS310-8G+2S+
# serial number = HN20BS6HEVP
/interface list
add comment="setup: temporary, remove at stage 12" name=SETUP
add comment="MAC access and neighbor discovery" name=MGMT
/ip neighbor discovery-settings
set discover-interface-list=MGMT
/ipv6 settings
set disable-ipv6=yes
/ip service webserver
set rest-plain=no rest-secure=no
/ip service
set ftp disabled=yes
set ssh available-from=10.77.10.0/24,192.168.77.0/24
set telnet disabled=yes
set www disabled=yes
set reverse-proxy disabled=yes
set www-ssl available-from=10.77.10.0/24,192.168.77.0/24 certificate=webfig \
    disabled=no tls-version=only-1.2
set winbox available-from=10.77.10.0/24,192.168.77.0/24
set api disabled=yes
set api-ssl disabled=yes
/interface bridge
add admin-mac=38:32:7A:53:D4:46 auto-mac=no frame-types=\
    admit-only-vlan-tagged name=bridge vlan-filtering=yes
/interface vlan
add interface=bridge name=vlan10-main vlan-id=10
/interface list member
add comment="setup: temporary, remove at stage 12" interface=ether8 list=\
    SETUP
add interface=vlan10-main list=MGMT
add comment="setup: temporary, remove at stage 12" interface=ether8 list=MGMT
/ip address
add address=192.168.77.2/24 comment="setup: temporary, remove at stage 12" \
    interface=ether8 network=192.168.77.0
/ip dhcp-client
add comment=MAIN interface=vlan10-main name=client1
/system clock
set time-zone-name=Europe/Minsk
/system identity
set name=crs310
/system ntp client
set enabled=yes
/tool bandwidth-server
set enabled=no
/tool mac-server
set allowed-interface-list=MGMT
/tool mac-server mac-winbox
set allowed-interface-list=MGMT
/tool mac-server ping
set enabled=no
/user group
add name=readonly policy="ssh,read,!local,!telnet,!ftp,!reboot,!write,!policy,\
    !test,!winbox,!password,!web,!sniff,!sensitive,!api,!romon,!rest-api"
/user ssh-keys
add info=claude@homenet key="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDonOSwRe91Td\
    H6s9mVnndV3tTbP0zR8Yfp0xVYMjUD2 claude@homenet" user=claude
add info=xionix@xio key="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL7nBTSd+Rjr8X2Nw\
    ZJaXuE1GZNAzaJvnH0mA4Di4tuw xionix@xio" user=admin
/interface bridge port
add bridge=bridge comment="trunk: rb5009" frame-types=admit-only-vlan-tagged \
    interface=ether1
add bridge=bridge comment="hybrid: ninkear-m7" interface=ether2 pvid=10
add bridge=bridge comment="access MAIN: pc" frame-types=\
    admit-only-untagged-and-priority-tagged interface=ether3 pvid=10
add bridge=bridge comment="access MAIN" frame-types=\
    admit-only-untagged-and-priority-tagged interface=ether4 pvid=10
add bridge=bridge comment="access MAIN" frame-types=\
    admit-only-untagged-and-priority-tagged interface=ether5 pvid=10
add bridge=bridge comment="access MAIN" frame-types=\
    admit-only-untagged-and-priority-tagged interface=ether6 pvid=10
add bridge=bridge comment="access MAIN" frame-types=\
    admit-only-untagged-and-priority-tagged interface=ether7 pvid=10
add bridge=bridge comment="access MAIN" frame-types=\
    admit-only-untagged-and-priority-tagged interface=sfp-sfpplus1 pvid=10
add bridge=bridge comment="access MAIN" frame-types=\
    admit-only-untagged-and-priority-tagged interface=sfp-sfpplus2 pvid=10
/interface bridge vlan
add bridge=bridge comment=MAIN tagged=bridge,ether1 vlan-ids=10
add bridge=bridge comment=IOT tagged=ether1,ether2 vlan-ids=20
