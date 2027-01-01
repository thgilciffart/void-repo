Disable the getty on the TTY configured in /etc/ly/config.ini (tty2 by default) before enabling Ly:
  sudo rm /var/service/agetty-tty2
  sudo ln -s /etc/sv/ly /var/service/
