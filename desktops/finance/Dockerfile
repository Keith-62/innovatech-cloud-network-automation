# Role-based virtual desktop for the CS3 access-provisioning demo.
# Base image: consol/ubuntu-xfce-vnc - Xfce4 desktop + TigerVNC server,
# already listens on 5901 for VNC. Guacamole's guacd is the only thing
# allowed to reach that port (see k8s/networkpolicy.yaml) - the employee
# never connects to this pod directly, same proxy-only pattern used
# elsewhere in this project (SSM for the workstation, the Narrekappe
# portal-proxy design for Proxmox consoles).
FROM consol/ubuntu-xfce-vnc:latest

USER 0
RUN apt-get update && apt-get install -y --no-install-recommends zenity \
    && rm -rf /var/lib/apt/lists/*

COPY apps /opt/apps
COPY desktop-entries /usr/share/applications/

RUN chmod +x /opt/apps/*.sh \
    && update-desktop-database /usr/share/applications || true

USER 1000
ENV VNC_RESOLUTION=1280x1024
