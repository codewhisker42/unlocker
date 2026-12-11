#!/bin/bash

iface=$(ip route | awk '/^default/ {print $5; exit}')
gateway=$(ip route | awk '/^default/ {print $3; exit}')
host_ip=$(ip addr show "$iface" | awk '/inet / {print $2; exit}' | cut -d/ -f1)
config="/root/.cfg_dropbear"

if [[ ! -f "$config" ]]; then

        read -rp "Server public key : " server_public_key
        read -rp "remote server addr :  " remote_server_addr
        read -rp "remote server port : " remote_server_port
        {
        echo "server_public_key: $server_public_key"
        echo "remote_server_addr: $remote_server_addr"
        echo "remote_server_port: $remote_server_port"
        } > $config
        server_public_key=$(awk -F ': ' '/^server_public_key:/ {print $2}' "$config")
        remote_server_addr=$(awk -F ': ' '/^remote_server_addr:/ {print $2}' "$config")
        remote_server_port=$(awk -F ': ' '/^remote_server_port:/ {print $2}' "$config")
else

        server_public_key=$(awk -F ': ' '/^server_public_key:/ {print $2}' $config)
        remote_server_addr=$(awk -F ': ' '/^remote_server_addr:/ {print $2}' $config)
        remote_server_port=$(awk -F ': ' '/^remote_server_port:/ {print $2}' $config)
        server_token=$(awk -F ': ' '/^server_token:/ {print $2}' $config)


fi

apt -y install dropbear dropbear-initramfs busybox curl strace

echo "$server_public_key" > /etc/dropbear/initramfs/authorized_keys

cat > /etc/dropbear/initramfs/dropbear.conf <<EOF

# You must run update-initramfs(8) to effect changes to this file (like
# for other files in the '/etc/dropbear/initramfs' directory).

#
# Command line options to pass to dropbear(8)
#
DROPBEAR_OPTIONS="-I 180 -j -k -p 7001 -s"

#
# On local (non-NFS) mounts, interfaces matching this pattern are
# brought down before exiting the ramdisk to avoid dirty network
# configuration in the normal kernel.
# The special value 'none' keeps all interfaces up and preserves routing
# tables and addresses.
#
#IFDOWN="*"

#DROPBEAR_SHUTDOWN_TIMEOUT=60
IP=$host_ip::$gateway:255.255.255.0:$HOSTNAME:$iface:off:$gateway:1.1.1.1

EOF

cat > /usr/share/initramfs-tools/hooks/curl << SH
#!/bin/sh
set -e

PREREQ=""
prereqs(){ echo "$PREREQ"; }

case "\$1" in
  prereqs) prereqs; exit 0 ;;
esac

. /usr/share/initramfs-tools/hook-functions
copy_exec /usr/bin/curl /usr/bin
exit 0
SH

cat > /usr/share/initramfs-tools/scripts/local-top/unlockerd <<SH
#!/bin/sh
set -e
PREREQ=""
prereqs(){ echo "\$PREREQ"; }

case "\$1" in
  prereqs) prereqs; exit 0 ;;
  "") : ;;
  *) exit 0 ;;
esac

now="\$(date)"
mkdir -p /run/initramfs 2>/dev/null || true
exec >/run/initramfs/unlockerd.log 2>&1

check_internet() {
  ping -c 1 -W 1 $remote_server_addr
}

send_curl() {
  echo "[\$now] Sending request to unlock -> $remote_server_addr:$remote_server_port (host=$host_ip, hostname=$HOSTNAME)"
  curl -H "X-Hostname: $HOSTNAME" --connect-timeout 3 "http://$remote_server_addr:$remote_server_port/unlock?host=\$host_ip"
}

while :; do
  if check_internet && send_curl; then
    echo "[\$now] Succès : requête envoyée"
    break
  fi
  echo "[\$now] Échec, nouvel essai dans 3s..."
  sleep 3
done

exit 0
SH
chmod +x /usr/share/initramfs-tools/scripts/local-top/unlockerd
chmod +x /usr/share/initramfs-tools/hooks/curl


update-initramfs -u