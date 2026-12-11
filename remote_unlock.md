# DECHIFFREMENT A DISTANCE

## 1/ Configuration de dropbear

### Installation des paquets nécessaires

```shell
$ apt -y install dropbear-initramfs dropbear busybox
```

### Configuration des fichiers

```shell
$ sed -i 's/#DROPBEAR_OPTIONS=""/DROPBEAR_OPTIONS="-I 180 -j -k -p 2000 -s"/g' /etc/dropbear/initramfs/dropbear.conf
```

Si nécessaire, il est possible de rajouter des informations précise concernant le réseau telle que l'ip de la machine, la gw, le dns :

```
IP=192.168.134.137::192.168.134.2:255.255.255.0:1.1.1.1
```

Une fois le fichier en place, il faut recharger l'image initramfs par cette commande :

```shell
$ update-initramfs -u
update-initramfs: Generating /boot/initrd.img-6.12.41+deb13-amd64
dropbear: WARNING: Invalid authorized_keys file, SSH login to initramfs won't work!
```

Un message warning apparaît c'est normal car le fichier authorized_keys n'existe pas encore.

Il faudra générer une paire de clé ssh sur la machine hôte depuis laquelle se connecter sur la debian:

```
# ssh-keygen -t rsa -b 4096 -f unlock_luks
```

> [!CAUTION]
>
> Attention à ne pas générer de clé ssh avec un algorithme de type ECDSA ou autre car dropbear semble pouvoir lire que les clés rsa.
>
> Et ne pas mettre de passphrase lors de la génération de la clé! Pour l'instant cette partie n'est pas automatisé pour renseigner la passphrase durant l'authentification ssh

**<u>Il faudra ensuite placer le contenu de la clé publique dans /etc/dropbear/initramfs/authorized_keys puis remettre à jour l'image initramfs</u>**

```shell
$ update-initramfs -u
update-initramfs: Generating /boot/initrd.img-6.12.41+deb13-amd64
$
```

Et si tout a bien fonctionner ça devrait fonctionner, maintenant redémarrer la machine et se reconnecter en ssh via la clé privé et le port 2000:

```shell
PS C:\Users\loulax> ssh root@192.168.134.137 -p 7001 -i unlock_luks
The authenticity of host '[192.168.134.137]:2000 ([192.168.134.137]:2000)' can't be established.
ED25519 key fingerprint is SHA256:lhceIReJd3SK7zBybZvYI2ia678R3SuHm+bBYulY6BU.
This key is not known by any other names.
Are you sure you want to continue connecting (yes/no/[fingerprint])? yes
Warning: Permanently added '[192.168.134.137]:2000' (ED25519) to the list of known hosts.
Enter passphrase for key 'unlock_luks':
To unlock root partition, and maybe others like swap, run `cryptroot-unlock`.


BusyBox v1.37.0 (Debian 1:1.37.0-6+b3) built-in shell (ash)
Enter 'help' for a list of built-in commands.

~ # cryptroot-unlock
Please unlock disk nvme0n1p5_crypt:
cryptsetup: nvme0n1p5_crypt set up successfully
~ # Connection to 192.168.134.137 closed by remote host.
Connection to 192.168.134.137 closed.
```

Il faudra saisir la passphrase de la clé privé si renseigné durant sa création et ensuite on arrive dans la console busybox permettant de déverrouiller le disque avec luks.

Une fois le disque déverrouillé le démon dropbear se stop et maintenant la machine redémarre avec les information ssh par défaut.

```shell

PS C:\Users\loulax> ssh root@192.168.134.137
root@192.168.134.137's password:

The programs included with the Debian GNU/Linux system are free software;
the exact distribution terms for each program are described in the
individual files in /usr/share/doc/*/copyright.

Debian GNU/Linux comes with ABSOLUTELY NO WARRANTY, to the extent
permitted by applicable law.
root@debian:~#
```

## 2/ Automatisation du déchiffrement

Une fois le service dropbear set up, il faudra automatiser ce processus afin de ne pas bloquer la machine durant le démarrage car dans l'état actuel une action manuelle est nécessaire.

Pour se faire il va falloir installer le paquet curl et modifier le comportement de l'initramfs afin de pouvoir effectuer une requête HTTP(s) pour permettre au serveur distant de déchiffrer le disque. 

```shell
$ apt -y install curl
```

Il faudra placer le binaire curl dans l'initramfs, voici un script qui nous permettra de faire ça :

```bash
#!/bin/sh
PREREQ=""
prereqs(){
	echo "$PREREQ"
}

case $1 in
prereqs)
	prereqs
	exit 0
	;;
esac

## En haut le header nécessaire à tous les scripts exécutés par l'initramfs
## En bas le réel contenu du script

. /usr/share/initramfs-tools/hook-functions
copy_exec /usr/bin/curl /usr/bin
mkdir -p ${DESTDIR}/etc/ssl/certs
cp /etc/ssl/certs/ca-certificates.crt ${DESTDIR}/etc/ssl/certs
```

Avant de regénérer l'initramfs, maintenant que nous avons tous le nécessaire pour joindre le serveur, il faut ajouter le script qui se chargera de le joindre lors du boot. 

```bash
#!/bin/sh
ip="192.168.134.143"
PREREQ=""
prereqs(){
	echo "$PREREQ"
}

case $1 in
prereqs)
	prereqs
	exit 0
	;;
esac

check_internet() {
if ping -c 1 1.1.1.1; then
	return 0
else
	return 1
fi
}

send_curl() {
	
	if curl --connect-timeout 3 "http://192.168.134.138:5000/unlock?token=DSFG4S56DF4G654SD65F4G&host=$ip&hostname=$HOSTNAME"; then
		
		sleep 65
		return 0
	
	else
	
		return 1
	
	fi
}

check_nice () {

	if [[ -f /nice ]]; then
	
		rm /nice
		return 0
		
	else 
		return 1
	fi
}

main() {

while true
	do
	if check_internet && send_curl && check_nice; then
		break
	fi
	sleep 3
done
}

main
```



### Bonus

Voici un script qui setup tout dropbear et initramfs sur le client directement :

> [!WARNING]
>
> Attention à bien mettre à jour dans le script les valeurs suivantes :
>
> - $SERVER_PUBLIC_KEY
> - $REMOTE_SERVER_ADDR
> - $REMOTE_SERVER_PORT



```bash
#!/bin/bash

iface=$(ip route | awk '/^default/ {print $5; exit}')
gateway=$(ip route | awk '/^default/ {print $3; exit}')
host_ip=$(ip addr show "$iface" | awk '/inet / {print $2; exit}' | cut -d/ -f1)
config="/root/.cfg_dropbear"
server_public_key="rsa..."sqqqq
remote_server_addr="192.168.x.x"
remote_server_port="5000"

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

cat > /usr/share/initramfs-tools/hooks/curl <<SH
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
```

###  Script cote serveur

```python
#!/bin/bash

### DEPLOY UNLOCKER SERVICES
apt -y install python3-{pip,venv}
cd /root
python3 -m venv unlocker
source unlocker/bin/activate
pip3 install flask gunicorn

ssh-keygen -t ecdsa -b 521 -b /root/client_luks

cat > /root/unlocker/main.py <<EOF
from flask import Flask, request, jsonify
import subprocess, time, json, pathlib, os

BASE_DIR = os.path.dirname(os.path.abspath(__file__))

app = Flask(__name__)

def push_passphrase(target_host: str, dropbear_port: str, passphrase: str):
    args = [
        "ssh",
        "-i", "/root/.ssh/client_luks",
        "-p", str(dropbear_port),
        "-o", "BatchMode=yes",
        "-o", "PreferredAuthentications=publickey",
        "-o", "StrictHostKeyChecking=no",
        "-o", "ConnectTimeout=5",
        f"root@{target_host}",
        "touch /nice && cat > /lib/cryptsetup/passfifo",
    ]
    return subprocess.run(
        args,
        input=passphrase,
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )



def check_host(ip: str, hostname: str) -> dict | None:
    hosts_path = os.path.join(BASE_DIR, "hosts.json")
    with open(hosts_path) as f:
        cfg = json.load(f)
    for name, params in cfg.items():
        if name == hostname and params.get("ip") == ip:
            if "passphrase_file" in params:
                try:
                    params["passphrase"] = pathlib.Path(params["passphrase_file"]).read_text().strip()
                except FileNotFoundError:
                    params["passphrase"] = None
            return params
    return None

@app.route("/unlock")
def unlock():
    client_ip = request.remote_addr
    client_hostname = request.headers.get("X-Hostname", None)

    print(f"Requête reçue de {client_ip} (hostname={client_hostname})")

    host_cfg = check_host(client_ip, client_hostname)
    if not host_cfg:
        return jsonify(error="Host not found", ip=client_ip, hostname=client_hostname), 404

    target_host = host_cfg["ip"]
    dropbear_port = host_cfg["dropbear_port"]
    luks_pass = host_cfg["passphrase"]

    print(f"-> Déverrouillage {target_host}:{dropbear_port} avec passphrase depuis {host_cfg['passphrase_file']}")

    res = push_passphrase(target_host, dropbear_port, luks_pass)

    print(f"SSH retour: rc={res.returncode}, stdout={res.stdout!r}, stderr={res.stderr!r}")

    if res.returncode != 0:
        return jsonify(
            rc=res.returncode,
            stdout=res.stdout,
            stderr=res.stderr,
        ), 502

    return jsonify(result="Unlocking in progress...", stdout=res.stdout), 200

if __name__ == "__main__":

    app.run(host="0.0.0.0", port=5000, debug=False)
EOF

cat > /root/unlocker/hosts.json <<EOF
{
  "client-1": {
    "ip": "192.168.10.14",
    "dropbear_port": "7001",
    #"passphrase_file": "/root/.pass_client-1"
  },
  "client-2": {
		"ip": "172.16.35.152",
		"dropbear_port": "7002",
		"passphrase_file": "/root/.pass_client-1"
	}
}
EOF

cat > /etc/systemd/system/unlocker.service <<EOF
[Unit]
Description=Flask Dropbear Unlocker
After=network.target

[Service]
User=root
Group=root
WorkingDirectory=/root/unlocker
ExecStart=/root/unlocker/bin/gunicorn --workers 4 --bind 0.0.0.0:5000 main:app
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload && systemctl start unlocker


echo "Please copy the following public ssh key on the client : "

cat /root/client_luks.pub

```

Host.json:

```json
{
  "client-1": {
    "ip": "192.168.10.14",
    "dropbear_port": "7001",
    "passphrase_file": "/root/.pass_client-1"
  },
  "client-2": {
		"ip": "172.16.35.152",
		"dropbear_port": "7002",
		"passphrase_file": "/root/.pass_client-1"
	}
}

```

Afin que le serveur web puisse tourner h24 sans action de la part d'un admin, je recommande d'utiliser systemd. Je vais créer un service unlocker.service qui se chargera automatiquement au démarrage:

```
[Unit]
Description=Flask Dropbear Unlocker
After=network.target

[Service]
User=root
Group=root
WorkingDirectory=/root/unlocker
ExecStart=/root/unlocker/bin/gunicorn --workers 4 --bind 0.0.0.0:5000 main:app
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

Pour setup le serveur directement voici un script :

```sh
#!/bin/bash

### DEPLOY UNLOCKER SERVICES

apt -y install python3-pip
cd /root
python3 -m venv unlocker
source unlocker/bin/activate
pip3 install flask gunicorn

ssh-keygen -t ecdsa -b 521 -b /root/client_luks

cat > /root/unlocker/main.py <<EOF

from flask import Flask, request, jsonify
import subprocess, time, json, pathlib

app = Flask(__name__)


def push_passphrase(target_host: str, dropbear_port: str, passphrase: str):
    args = [
        "ssh",
        "-i", "/root/client_luks",
        "-p", str(dropbear_port),
        "-o", "BatchMode=yes",
        "-o", "PreferredAuthentications=publickey",
        "-o", "StrictHostKeyChecking=yes",
        "-o", "ConnectTimeout=5",
        f"root@{target_host}",
        "touch /nice && cat > /lib/cryptsetup/passfifo",
    ]
    return subprocess.run(
        args,
        input=passphrase,
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )


def check_host(ip: str, hostname: str) -> dict | None:
    with open("hosts.json") as f:
        cfg = json.load(f)

    for name, params in cfg.items():
        if name == hostname and params.get("ip") == ip:
            if "passphrase_file" in params:
                try:
                    params["passphrase"] = pathlib.Path(params["passphrase_file"]).read_text().strip()
                except FileNotFoundError:
                    params["passphrase"] = None
            return params
    return None

@app.route("/unlock")
def unlock():
    client_ip = request.remote_addr
    client_hostname = request.headers.get("X-Hostname", None)

    print(f"Requête reçue de {client_ip} (hostname={client_hostname})")

    host_cfg = check_host(client_ip, client_hostname)
    if not host_cfg:
        return jsonify(error="Host not found", ip=client_ip, hostname=client_hostname), 404

    target_host = host_cfg["ip"]
    dropbear_port = host_cfg["dropbear_port"]
    luks_pass = host_cfg["passphrase"]

    print(f"-> Déverrouillage {target_host}:{dropbear_port} avec passphrase depuis {host_cfg['passphrase_file']}")

    res = push_passphrase(target_host, dropbear_port, luks_pass)

    print(f"SSH retour: rc={res.returncode}, stdout={res.stdout!r}, stderr={res.stderr!r}")

    if res.returncode != 0:
        return jsonify(
            rc=res.returncode,
            stdout=res.stdout,
            stderr=res.stderr,
        ), 502

    return jsonify(result="Unlocking in progress...", stdout=res.stdout), 200

if __name__ == "__main__":

    app.run(host="0.0.0.0", port=5000, debug=False)
EOF

cat > /root/unlocker/hosts.json <<EOF
{
  "client-1": {
    "ip": "192.168.10.14",
    "dropbear_port": "7001",
    #"passphrase_file": "/root/.pass_client-1"
  },
  "client-2": {
		"ip": "172.16.35.152",
		"dropbear_port": "7002",
		"passphrase_file": "/root/.pass_client-1"
	}
}
EOF

cat > /etc/systemd/system/unlocker.service <<EOF
[Unit]
Description=Flask Dropbear Unlocker
After=network.target

[Service]
User=root
Group=root
WorkingDirectory=/root/unlocker
ExecStart=/root/unlocker/bin/gunicorn --workers 4 --bind 0.0.0.0:5000 main:app
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload && systemctl start unlocker


echo "Please copy the following public ssh key on the client : "

cat /root/client_luks.pub
```

> [!NOTE]
>
> Pour ceux qui souhaite utiliser https afin que le service flask ne soit pas exposé de manière non chiffré, soit on configure directement le service soit on passe par un reverse proxy qui se chargera de rediriger les requêtes vers le service car toutes les flux sont en clair actuellement...

