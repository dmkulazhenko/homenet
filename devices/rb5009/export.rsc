# 2026-12-15 01:56:28 by RouterOS 7.25.3
# software id = KSTT-J998
#
# model = RB5009UPr+S+
# serial number = HN20BXMKR3C
/interface list
add comment="uplink to the internet" name=WAN
add comment="setup: temporary, remove at stage 12" name=SETUP
/ip neighbor discovery-settings
set discover-interface-list=SETUP
/ipv6 settings
set disable-ipv6=yes
/ip dhcp-server network
add address=192.168.77.0/24 comment="setup: temporary, remove at stage 12" \
    dns-server=192.168.77.1 gateway=192.168.77.1
/ip pool
add comment="setup: temporary, remove at stage 12" name=setup ranges=\
    192.168.77.100-192.168.77.199
/interface ethernet
set [ find default-name=ether7 ] poe-out=off
set [ find default-name=ether8 ] poe-out=off
/interface list member
add interface=ether8 list=WAN
add comment="setup: temporary, remove at stage 12" interface=ether7 list=\
    SETUP
/ip address
add address=192.168.77.1/24 comment="setup: temporary, remove at stage 12" \
    interface=ether7 network=192.168.77.0
/ip dhcp-client
add comment=WAN interface=ether8 name=client1 use-peer-dns=no use-peer-ntp=no
/ip dhcp-server
add address-pool=setup comment="setup: temporary, remove at stage 12" \
    interface=ether7 lease-time=1h name=setup
/ip dns
set allow-remote-requests=yes servers=1.1.1.1,9.9.9.9
/ip firewall filter
add action=accept chain=input comment="setup: temporary, remove at stage 12" \
    in-interface-list=SETUP
add action=accept chain=input comment=\
    "input: established, related, untracked" connection-state=\
    established,related,untracked
add action=drop chain=input comment="input: drop invalid" connection-state=\
    invalid
add action=accept chain=input comment="input: ping" protocol=icmp
add action=drop chain=input comment="input: drop everything else"
add action=accept chain=forward comment=\
    "forward: established, related, untracked" connection-state=\
    established,related,untracked
add action=drop chain=forward comment="forward: drop invalid" \
    connection-state=invalid
add action=accept chain=forward comment=\
    "setup: temporary, remove at stage 12" in-interface-list=SETUP \
    out-interface-list=WAN
add action=drop chain=forward comment="forward: drop everything else"
/ip firewall nat
add action=masquerade chain=srcnat comment="nat: masquerade to WAN" \
    out-interface-list=WAN
/system clock
set time-zone-name=Europe/Minsk
/system identity
set name=rb5009
/tool mac-server
set allowed-interface-list=SETUP
/tool mac-server mac-winbox
set allowed-interface-list=SETUP
