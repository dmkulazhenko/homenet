# by RouterOS 7.25.3
# software id = 38MS-04YD
#
# model = CRS310-8G+2S+
# serial number = HN20BS6HEVP
/interface list
add comment="setup: temporary, remove at stage 12" name=SETUP
/ip neighbor discovery-settings
set discover-interface-list=SETUP
/ipv6 settings
set disable-ipv6=yes
/interface bridge
add admin-mac=38:32:7A:53:D4:46 auto-mac=no name=bridge
/interface list member
add comment="setup: temporary, remove at stage 12" interface=ether8 list=\
    SETUP
/ip address
add address=192.168.77.2/24 comment="setup: temporary, remove at stage 12" \
    interface=ether8 network=192.168.77.0
/ip dns
set servers=192.168.77.1
/ip route
add comment="setup: temporary, remove at stage 12" dst-address=0.0.0.0/0 \
    gateway=192.168.77.1
/system clock
set time-zone-name=Europe/Minsk
/system identity
set name=crs310
/tool mac-server
set allowed-interface-list=SETUP
/tool mac-server mac-winbox
set allowed-interface-list=SETUP
/user group
add name=readonly policy="ssh,read,!local,!telnet,!ftp,!reboot,!write,!policy,\
    !test,!winbox,!password,!web,!sniff,!sensitive,!api,!romon,!rest-api"
/user ssh-keys
add info=claude@homenet key="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDonOSwRe91Td\
    H6s9mVnndV3tTbP0zR8Yfp0xVYMjUD2 claude@homenet" user=claude
add info=xionix@xio key="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL7nBTSd+Rjr8X2Nw\
    ZJaXuE1GZNAzaJvnH0mA4Di4tuw xionix@xio" user=admin
/interface bridge port
add bridge=bridge interface=ether1
add bridge=bridge interface=ether2
add bridge=bridge interface=ether3
add bridge=bridge interface=ether4
add bridge=bridge interface=ether5
add bridge=bridge interface=ether6
add bridge=bridge interface=ether7
add bridge=bridge interface=sfp-sfpplus1
add bridge=bridge interface=sfp-sfpplus2
