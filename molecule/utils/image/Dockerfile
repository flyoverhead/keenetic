# A Keenetic router as the role first meets it: Entware under /opt, its dropbear
# on port 22 with the factory root password, no Entware python3, plus stand-ins
# for the KeeneticOS pieces the role reads (ndmc, the RCI API, firmware modules).
FROM debian:13

ARG ENTWARE_URL=http://bin.entware.net/aarch64-k3.10/installer

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates iproute2 python3 wget \
    && rm -rf /var/lib/apt/lists/*

# The steps of Entware's generic.sh installer, written out.
RUN mkdir -p /opt/bin /opt/etc /opt/lib/opkg /opt/tmp /opt/var/lock \
    && wget -q "$ENTWARE_URL/opkg" -O /opt/bin/opkg \
    && chmod 755 /opt/bin/opkg \
    && wget -q "$ENTWARE_URL/opkg.conf" -O /opt/etc/opkg.conf \
    && /opt/bin/opkg update \
    && /opt/bin/opkg install entware-opt busybox dropbear \
    && chmod 777 /opt/tmp \
    && rm -rf /opt/var/opkg-lists/*

# Real files under /opt/etc, as on KeeneticOS, whose /etc is read-only: Entware's
# glibc and shadow read these, and shadow refuses symlinks. SHA-512, not Debian's
# default yescrypt, which Entware's glibc 2.27 crypt cannot verify.
RUN echo root:keenetic | chpasswd -c SHA512 \
    && for f in passwd group shells shadow gshadow; do cp /etc/$f /opt/etc/$f; done

COPY ndmc /bin/ndmc
COPY lsmod insmod /usr/local/lib/kmod-shim/
COPY rci.py /usr/local/lib/rci.py
COPY entrypoint.sh /entrypoint.sh

# Over Entware busybox's applets, first on the init scripts' PATH. busybox is
# preinstalled so the role's `opkg state: present` never restores the applets.
RUN chmod 755 /bin/ndmc /usr/local/lib/kmod-shim/lsmod /usr/local/lib/kmod-shim/insmod /entrypoint.sh \
    && ln -sf /usr/local/lib/kmod-shim/lsmod /opt/sbin/lsmod \
    && ln -sf /usr/local/lib/kmod-shim/insmod /opt/sbin/insmod

STOPSIGNAL SIGKILL

ENTRYPOINT ["/entrypoint.sh"]
