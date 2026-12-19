# GeForce GTX 1060 6GB (Pascal), for the transcoding of Jellyfin. Pods reach it through the runtime
# class `nvidia` (k3s/infrastructure/nvidia), without requesting a nvidia.com/gpu resource.
{ config, pkgs, ... }:
let
  toolkit = config.hardware.nvidia-container-toolkit.package;
  runtime = "${pkgs.lib.getOutput "tools" toolkit}/bin/nvidia-container-runtime";
in
{
  # The driver is not free software.
  nixpkgs.config.allowUnfree = true;

  # Loads the driver; X itself stays disabled.
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    # The last branch that supports Pascal: neither the open modules nor the branches after 580 do.
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
    open = false;
    # Keeps the GPU initialized between two transcodes.
    nvidiaPersistenced = true;
  };

  # Generates at boot the CDI description of the GPU, in /var/run/cdi.
  hardware.nvidia-container-toolkit.enable = true;

  # The runtime turns NVIDIA_VISIBLE_DEVICES of the pods into the CDI devices described above: the
  # legacy mode looks for the driver in the paths of a usual distribution.
  environment.etc."nvidia-container-runtime/config.toml".text = ''
    [nvidia-container-runtime]
    mode = "cdi"
    runtimes = ["runc"]

    [nvidia-container-runtime.modes.cdi]
    default-kind = "nvidia.com/gpu"
    spec-dirs = ["/etc/cdi", "/var/run/cdi"]
  '';

  # The runtime class `nvidia` of containerd. k3s adds it itself only when it finds the runtime in
  # the paths of a usual distribution.
  services.k3s.containerdConfigTemplateV3 = ''
    {{ template "base" . }}

    [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.'nvidia']
      runtime_type = "io.containerd.runc.v2"

    [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.'nvidia'.options]
      BinaryName = "${runtime}"
      SystemdCgroup = true
  '';
}
