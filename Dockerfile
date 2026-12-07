FROM ghcr.io/its-me/archlinux:builder

# makepkg refuses to run as root
RUN useradd -m builder

COPY entrypoint.sh /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
