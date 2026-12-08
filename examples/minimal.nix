# A minimal system for the board with its expansion board: the one the
# flake's sd-image packages build. Copy it as a starting point.
#
# Log in as nixos on a local console (UART0, the 3-pin debug header, at
# 115200 baud; a screen and a keyboard only with
# hardware.orangepi-zero2w.hdmi.enable = true): the password is empty there,
# and sudo needs none, so set a password at the first login. sshd refuses
# empty passwords: for ssh, add a key below or set a password first.
{
  hardware.orangepi-zero2w.expansionBoard.enable = true;

  networking.hostName = "opi-zero2w";

  users.users.nixos = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    initialHashedPassword = "";
    openssh.authorizedKeys.keys = [ ];
  };
  security.sudo.wheelNeedsPassword = false;
  services.openssh.enable = true;

  system.stateVersion = "26.05";
}
