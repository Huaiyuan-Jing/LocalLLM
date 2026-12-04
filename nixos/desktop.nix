{ ... }:
{
  imports = [ ./default.nix ];

  services.localllm = {
    enable = true;
    inhibitSleep = true;
  };
}
