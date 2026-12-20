# Pods reach the GPU through the runtime class `nvidia` (k3s/infrastructure/nvidia), without
# requesting a nvidia.com/gpu resource.
{ config, pkgs, ... }:
let
  toolkit = config.hardware.nvidia-container-toolkit.package;
  runtime = "${pkgs.lib.getOutput "tools" toolkit}/bin/nvidia-container-runtime";
in
{
  hardware.nvidia.nvidiaPersistenced = true;

  hardware.nvidia-container-toolkit.enable = true;

  # The legacy mode looks for the driver in the paths of a usual distribution.
  environment.etc."nvidia-container-runtime/config.toml".text = ''
    [nvidia-container-runtime]
    mode = "cdi"
    runtimes = ["runc"]

    [nvidia-container-runtime.modes.cdi]
    default-kind = "nvidia.com/gpu"
    spec-dirs = ["/etc/cdi", "/var/run/cdi"]
  '';

  # k3s adds this runtime class itself only when it finds the runtime in the paths of a usual
  # distribution.
  services.k3s.containerdConfigTemplateV3 = ''
    {{ template "base" . }}

    [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.'nvidia']
      runtime_type = "io.containerd.runc.v2"

    [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.'nvidia'.options]
      BinaryName = "${runtime}"
      SystemdCgroup = true
  '';
}
