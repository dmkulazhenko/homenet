# by RouterOS 7.25.3
# software id = KSTT-J998
#
# model = RB5009UPr+S+
# serial number = HN20BXMKR3C
/interface list
add comment="uplink to the internet" name=WAN
add comment="vlan MAIN" name=MAIN
add comment="vlan IOT" name=IOT
add comment="MAC access and neighbor discovery" name=MGMT
add comment="WireGuard clients" name=VPN
/ip neighbor discovery-settings
set discover-interface-list=MGMT
/ipv6 settings
set disable-ipv6=yes
/ip dhcp-server network
add address=10.77.10.0/24 comment=MAIN dns-server=10.77.10.1 domain=\
    home.xionix.xyz gateway=10.77.10.1 ntp-server=10.77.10.1
add address=10.77.20.0/24 comment=IOT dns-server=10.77.20.1 domain=\
    home.xionix.xyz gateway=10.77.20.1 ntp-server=10.77.20.1
/ip dns static
add address=10.77.10.24 comment="ha: reverse-proxy" name=ha.home.xionix.xyz \
    ttl=5m type=A
add address=10.77.10.1 comment="inventory.yaml dns.records" name=\
    router.home.xionix.xyz ttl=5m type=A
add address=10.77.10.2 comment="inventory.yaml dns.records" name=\
    switch-main.home.xionix.xyz ttl=5m type=A
add address=10.77.10.20 comment="inventory.yaml dns.records" name=\
    server.home.xionix.xyz ttl=5m type=A
add address=10.77.10.23 comment="inventory.yaml dns.records" name=\
    proxy-nord.home.xionix.xyz ttl=5m type=A
add address=10.77.10.50 comment="inventory.yaml dns.records" name=\
    pc.home.xionix.xyz ttl=5m type=A
add address=10.77.20.11 comment="inventory.yaml dns.records" name=\
    iot-hub.home.xionix.xyz ttl=5m type=A
add address=10.77.10.24 comment="inventory.yaml dns.records" name=\
    pve.home.xionix.xyz ttl=5m type=A
add address=10.77.10.24 comment="inventory.yaml dns.records" name=\
    unifi.home.xionix.xyz ttl=5m type=A
add address=10.77.10.24 comment="inventory.yaml dns.records" name=\
    router-ui.home.xionix.xyz ttl=5m type=A
add address=10.77.10.24 comment="inventory.yaml dns.records" name=\
    switch-main-ui.home.xionix.xyz ttl=5m type=A
add address=10.77.20.12 comment="inventory.yaml dns.records" name=\
    iot-mqtt.home.xionix.xyz ttl=5m type=A
/ip pool
add name=main ranges=10.77.10.100-10.77.10.199
add name=iot ranges=10.77.20.200-10.77.20.249
/ip service webserver
set rest-plain=no rest-secure=no
/ip service
set ftp disabled=yes
set ssh available-from=10.77.10.0/24,10.77.99.0/24
set telnet disabled=yes
set www disabled=yes
set www-ssl available-from=10.77.10.0/24,10.77.99.0/24 certificate=webfig \
    disabled=no tls-version=only-1.2
set reverse-proxy disabled=yes
set winbox available-from=10.77.10.0/24,10.77.99.0/24
set api disabled=yes
set api-ssl disabled=yes
/interface bridge
add admin-mac=38:32:7A:55:A6:C5 auto-mac=no frame-types=\
    admit-only-vlan-tagged name=bridge vlan-filtering=yes
/interface ethernet
set [ find default-name=ether1 ] poe-out=off
set [ find default-name=ether7 ] poe-out=off
set [ find default-name=ether8 ] mac-address=E0:D3:62:A7:01:F9 poe-out=off
/interface wireguard
add comment="VPN: WireGuard server" listen-port=32123 mtu=1420 name=wg-home
/interface vlan
add interface=bridge name=vlan10-main vlan-id=10
add interface=bridge name=vlan20-iot vlan-id=20
/interface list member
add interface=ether8 list=WAN
add interface=vlan10-main list=MAIN
add interface=vlan20-iot list=IOT
add interface=vlan10-main list=MGMT
add interface=wg-home list=VPN
/interface wireguard peers
add allowed-address=10.77.99.11/32 !client-listen-port comment=xio-iph \
    interface=wg-home name=xio-iph public-key=\
    "HMO9EhWdohf860J3yJ3IILQ5Fi5GpsHp0lSM4BeuCT8=" responder=yes
add allowed-address=10.77.99.12/32 !client-listen-port comment=unh-iph \
    interface=wg-home name=unh-iph public-key=\
    "isPsgksyZFP96HyUSlbt4umWlPI/sIN2Qzh0MoYUyVM=" responder=yes
add allowed-address=10.77.99.13/32 !client-listen-port comment=xio-mbp \
    interface=wg-home name=xio-mbp public-key=\
    "yfbqdOQMJWwIajd6HKpmhbALgqUgffVNZAWGTGdUCxg=" responder=yes
add allowed-address=10.77.99.14/32 !client-listen-port comment=xio-ipd \
    interface=wg-home name=xio-ipd public-key=\
    "Nn5lmnxfoO/lToUjg25fdauxx4chy1iD59yTYADtAlc=" responder=yes
/ip address
add address=10.77.10.1/24 comment=MAIN interface=vlan10-main network=\
    10.77.10.0
add address=10.77.20.1/24 comment=IOT interface=vlan20-iot network=10.77.20.0
add address=10.77.99.1/24 comment=VPN interface=wg-home network=10.77.99.0
/ip dhcp-client
add comment=WAN interface=ether8 name=client1 use-peer-dns=no use-peer-ntp=no
/ip dhcp-server
add address-pool=main interface=vlan10-main lease-time=1d name=main
add address-pool=iot interface=vlan20-iot lease-time=1h name=iot
/ip dhcp-server lease
add address=10.77.10.50 comment=pc mac-address=10:FF:E0:2E:11:D9 server=main
add address=10.77.10.2 comment=crs310 mac-address=38:32:7A:53:D4:46 server=\
    main
add address=10.77.10.20 comment=ninkear-m7 mac-address=E0:51:D8:20:9E:CA \
    server=main
add address=10.77.10.22 comment=unifi-controller mac-address=\
    BC:24:11:77:10:22 server=main
add address=10.77.10.11 comment=ap1 mac-address=74:F9:2C:BE:0C:FF server=main
add address=10.77.10.24 comment=reverse-proxy mac-address=BC:24:11:77:10:24 \
    server=main
add address=10.77.20.10 address-lists=iot-internet comment=home-assistant \
    mac-address=BC:24:11:77:20:10 server=iot
add address=10.77.20.11 address-lists=iot-internet comment=slzb-mr5u \
    mac-address=72:AF:09:BD:E2:7C server=iot
add address=10.77.20.12 comment=mqtt-broker mac-address=BC:24:11:77:20:12 \
    server=iot
add address=10.77.20.100 address-lists=iot-internet comment=\
    air-monitor-lounge mac-address=58:2D:34:71:82:36 server=iot
add address=10.77.20.101 address-lists=iot-internet comment=\
    air-monitor-kitchen mac-address=58:2D:34:71:82:AC server=iot
add address=10.77.20.102 address-lists=iot-internet comment=\
    air-monitor-bedroom mac-address=58:2D:34:71:82:AA server=iot
add address=10.77.20.103 address-lists=iot-internet comment=\
    air-monitor-office-sus mac-address=58:2D:34:71:82:71 server=iot
add address=10.77.10.23 comment=wireproxy mac-address=BC:24:11:77:10:23 \
    server=main
add address=10.77.20.105 address-lists=iot-internet comment=bedside-lamp \
    mac-address=CC:4D:75:7B:29:2B server=iot
/ip dns
set allow-remote-requests=yes servers=1.1.1.1,9.9.9.9
/ip firewall filter
add action=accept chain=input comment=\
    "input: established, related, untracked" connection-state=\
    established,related,untracked
add action=drop chain=input comment="input: drop invalid" connection-state=\
    invalid
add action=accept chain=input comment="input: ping" protocol=icmp
add action=accept chain=input comment="input: MAIN, everything" \
    in-interface-list=MAIN
add action=accept chain=input comment="input: IOT DNS, DHCP, NTP" dst-port=\
    53,67,123 in-interface-list=IOT protocol=udp
add action=accept chain=input comment="input: IOT DNS over TCP" dst-port=53 \
    in-interface-list=IOT protocol=tcp
add action=accept chain=input comment="input: WireGuard from internet" \
    dst-port=32123 in-interface-list=WAN protocol=udp
add action=accept chain=input comment="input: VPN, everything" \
    in-interface-list=VPN
add action=drop chain=input comment="input: drop everything else"
add action=accept chain=forward comment=\
    "forward: established, related, untracked" connection-state=\
    established,related,untracked
add action=drop chain=forward comment="forward: drop invalid" \
    connection-state=invalid
add action=accept chain=forward comment="forward: MAIN to internet" \
    in-interface-list=MAIN out-interface-list=WAN
add action=accept chain=forward comment="forward: MAIN to IOT" \
    in-interface-list=MAIN out-interface-list=IOT
add action=accept chain=forward comment=\
    "forward: IOT to internet, iot-internet only" in-interface-list=IOT \
    out-interface-list=WAN src-address-list=iot-internet
add action=accept chain=forward comment="forward: VPN to internet" \
    in-interface-list=VPN out-interface-list=WAN
add action=accept chain=forward comment="forward: VPN to MAIN" \
    in-interface-list=VPN out-interface-list=MAIN
add action=accept chain=forward comment="forward: VPN to IOT" \
    in-interface-list=VPN out-interface-list=IOT
add action=accept chain=forward comment="forward: MAIN to VPN" \
    in-interface-list=MAIN out-interface-list=VPN
add action=drop chain=forward comment="forward: drop everything else"
/ip firewall nat
add action=masquerade chain=srcnat comment="nat: masquerade to WAN" \
    out-interface-list=WAN
add action=redirect chain=dstnat comment="nat: IOT NTP to router" \
    dst-address-type=!local dst-port=123 in-interface-list=IOT protocol=udp \
    to-ports=123
/system clock
set time-zone-name=Europe/Minsk
/system identity
set name=rb5009
/system ntp client
set enabled=yes
/system ntp server
set enabled=yes
/system ntp client servers
add address=time.cloudflare.com
add address=pool.ntp.org
/system script
add comment="Wake-on-LAN: pc" dont-require-permissions=no name=wake-pc owner=\
    admin policy=read,write,test source="/tool/wol interface=vlan10-main mac=1\
    0:FF:E0:2E:11:D9; :log info \"wake-pc: magic packet sent to pc\""
/system logging action
set 1 disk-file-count=5 disk-lines-per-file=2000
/system logging
add action=disk topics=critical
add action=disk topics=error
add action=disk topics=warning
add action=disk topics=info,!account,!ssh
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
add bridge=bridge comment="trunk: crs310" frame-types=admit-only-vlan-tagged \
    interface=ether1
add bridge=bridge comment="hybrid: ap1" interface=ether2 pvid=10
add bridge=bridge comment="hybrid: ap2" interface=ether3 pvid=10
add bridge=bridge comment="hybrid: ap3" interface=ether4 pvid=10
add bridge=bridge comment="hybrid: ap4" interface=ether5 pvid=10
add bridge=bridge comment="access IOT: slzb-mr5u" frame-types=\
    admit-only-untagged-and-priority-tagged interface=ether6 pvid=20
add bridge=bridge comment="access MAIN" frame-types=\
    admit-only-untagged-and-priority-tagged interface=ether7 pvid=10
/interface bridge vlan
add bridge=bridge comment=MAIN tagged=bridge,ether1 vlan-ids=10
add bridge=bridge comment=IOT tagged=\
    bridge,ether1,ether2,ether3,ether4,ether5 vlan-ids=20
