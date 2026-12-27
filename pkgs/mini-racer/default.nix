# JavaScript engine (V8) for Python, not available in nixpkgs.
# Uses the prebuilt wheel, building V8 from source takes hours.
{
  lib,
  stdenv,
  buildPythonPackage,
  fetchurl,
  autoPatchelfHook,
  python,
}:

buildPythonPackage rec {
  pname = "mini-racer";
  version = "0.14.1";
  format = "wheel";

  src = fetchurl {
    url = "https://files.pythonhosted.org/packages/c2/3c/c5bd479784826bbbc69f713aae2bcfd5ef353ba4e5e0e661666938474535/mini_racer-${version}-py3-none-manylinux_2_27_x86_64.whl";
    hash = "sha256-zfOgiOE2PxamlSiPiCq/drNwW44d8hQYIIuH7QEAN6Q=";
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ (lib.getLib stdenv.cc.cc) ];

  # The Home Assistant service isn't allowed to create executable memory
  # (MemoryDenyWriteExecute). V8's JIT compiler needs that and would crash all of
  # Home Assistant, so only interpret the JavaScript.
  postInstall = ''
    substituteInPlace $out/${python.sitePackages}/py_mini_racer/_dll.py \
      --replace-fail '("--single-threaded",)' '("--single-threaded", "--jitless")'
  '';

  # Run some JavaScript under the same kind of restriction as the service
  checkPhase = ''
    runHook preCheck

    PYTHONPATH="$out/${python.sitePackages}:$PYTHONPATH" ${python.interpreter} - <<'EOF'
    import ctypes

    PR_SET_MDWE = 65
    PR_MDWE_REFUSE_EXEC_GAIN = 1
    args = [ctypes.c_ulong(v) for v in (PR_MDWE_REFUSE_EXEC_GAIN, 0, 0, 0)]
    assert ctypes.CDLL(None).prctl(PR_SET_MDWE, *args) == 0, "PR_SET_MDWE failed"

    from py_mini_racer import MiniRacer

    js = MiniRacer()
    js.eval("function sum(n) { let s = 0; for (let i = 0; i < n; i++) s += i; return s; }")
    assert js.call("sum", 1000000) == 499999500000

    # Close explicitly, the implicit cleanup at interpreter exit can deadlock
    js.close()
    EOF

    runHook postCheck
  '';

  meta = {
    description = "Minimal, modern embedded V8 for Python";
    homepage = "https://github.com/bpcreech/PyMiniRacer";
    license = lib.licenses.isc;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
}
