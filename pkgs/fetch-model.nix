{ curl, python3, writeShellApplication }:
writeShellApplication {
  name = "fetch-model";
  runtimeInputs = [ curl ];
  text = ''
    exec ${python3}/bin/python3 ${./fetch_model.py} ${../models/qwen4-ud-iq4-xs.json} "$@"
  '';
}
