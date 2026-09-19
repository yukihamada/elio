#!/usr/bin/env python3
"""Run production-path XCTest on a fresh CI-only simulator or native Catalyst host.

No model curl/cache and no API credentials: ModelLoader downloads inside the app.
Only JSON and xcresult are retained; the 1.26 GB model stays on the CI runner.
"""
import argparse
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--platform", choices=["simulator", "catalyst"], default="simulator")
    args = parser.parse_args()
    catalyst = args.platform == "catalyst"
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise SystemExit("Large-model test is restricted to GitHub Actions")
    # Hosted XCTest otherwise runs onboarding, unrelated model downloads and API
    # registration before the test begins. Only replace the app entry point on
    # the ephemeral runner; production ModelLoader/CoreMLInference/LlamaInference
    # stay byte-for-byte unchanged. This is component integration, not a UI test.
    entry = Path("LocalAIAgent/App/LocalAIAgentApp.swift")
    if "@main\nstruct LocalAIAgentApp: App" not in entry.read_text():
        raise RuntimeError("Unexpected app entry point")
    entry.write_text('''import SwiftUI
@main
struct LocalAIAgentApp: App {
    var body: some Scene {
        WindowGroup { Text("CI model integration host") }
    }
}
''')
    runtime = "macOS Mac Catalyst" if catalyst else "com.apple.CoreSimulator.SimRuntime.iOS-26-2"
    simulator = None if catalyst else run("xcrun", "simctl", "create", "Elio Full Model Verification",
                                         "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro", runtime)
    build = Path("build")
    build.mkdir(exist_ok=True)
    (build / "full-model-environment.json").write_text(json.dumps({
        "commit": os.environ["GITHUB_SHA"], "run": os.environ["GITHUB_RUN_ID"],
        "runtime": runtime, "simulator": simulator,
        "xcode": run("xcodebuild", "-version"),
        "architecture": run("uname", "-m"),
        "os": run("sw_vers"), "platform": args.platform,
        "physicalDevice": False,
        "host": "CI-only minimal SwiftUI entry point; no AppState/onboarding",
        "metalValidation": "disabled for inference timing",
    }, indent=2))
    if not catalyst:
        subprocess.run(["xcrun", "simctl", "bootstatus", simulator, "-b"], check=True)
    destination = "platform=macOS,variant=Mac Catalyst,arch=arm64" if catalyst else f"platform=iOS Simulator,id={simulator}"
    common = ["-destination", destination,
              "-parallel-testing-enabled", "NO"]
    settings = ["CODE_SIGNING_ALLOWED=NO", "SUPPORTS_MACCATALYST=YES", "ENABLE_TESTABILITY=YES"] if catalyst else ["CODE_SIGN_IDENTITY=", "CODE_SIGNING_REQUIRED=NO"]
    subprocess.run(["xcodebuild", "build-for-testing", "-project", "ElioChat.xcodeproj",
                    "-scheme", "ElioChat", "-configuration", "Release" if catalyst else "Debug",
                    "-derivedDataPath", "build/full-model", *common,
                    *settings], check=True)
    specs = list(Path("build/full-model/Build/Products").glob("*.xctestrun"))
    if len(specs) != 1:
        raise RuntimeError(f"Expected exactly one xctestrun, got {len(specs)}")
    spec = specs[0]
    content = plistlib.loads(spec.read_bytes())
    targets = []

    def inject(value):
        if isinstance(value, dict):
            if "TestBundlePath" in value:
                value.setdefault("EnvironmentVariables", {})["ELIO_CI_FULL_MODEL"] = "1"
                value["EnvironmentVariables"].update({
                    "MTL_DEBUG_LAYER": "0", "MTL_SHADER_VALIDATION": "0",
                    "METAL_DEVICE_WRAPPER_TYPE": "0",
                })
                targets.append(value["TestBundlePath"])
            for child in list(value.values()):
                inject(child)
        elif isinstance(value, list):
            for child in value:
                inject(child)

    inject(content)
    if not targets:
        raise RuntimeError("No test targets to enable; refuse an accidental skip")
    spec.write_bytes(plistlib.dumps(content))
    try:
        subprocess.run(["xcodebuild", "test-without-building", "-xctestrun", str(spec),
                        *common, "-only-testing:LocalAIAgentTests/ModelLoaderTests/testRealModelDownloadLoadAndInference",
                        "-test-timeouts-enabled", "YES", "-default-test-execution-time-allowance", "1800",
                        "-maximum-test-execution-time-allowance", "1800",
                        "-resultBundlePath", "TestResults.xcresult"], check=True)
    finally:
        if catalyst:
            candidates = [Path.home() / "Documents/full-model-evidence.json",
                          Path.home() / "Library/Containers/love.elio.app/Data/Documents/full-model-evidence.json"]
            evidence = next((path for path in candidates if path.exists()), candidates[0])
        else:
            container = run("xcrun", "simctl", "get_app_container", simulator, "love.elio.app", "data")
            evidence = Path(container) / "Documents/full-model-evidence.json"
        if evidence.exists():
            shutil.copyfile(evidence, build / evidence.name)
            print(evidence.read_text(), flush=True)
        model = evidence.parent / "Models/eliochat-1.7b-v3.gguf"
        if not catalyst and model.exists():
            subprocess.run(["python3", "scripts/compare-model-reference.py", str(model)], check=True)
        if Path("TestResults.xcresult").exists():
            summary = run("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", "TestResults.xcresult")
            (build / "full-model-test-summary.json").write_text(summary)
            print(summary, flush=True)
    result = json.loads((build / "full-model-evidence.json").read_text())
    if result.get("stage") != "passed":
        raise RuntimeError("The real-model test did not reach its final assertions")
    summary = json.loads((build / "full-model-test-summary.json").read_text())
    if summary.get("passedTests") != 1 or summary.get("failedTests") != 0 or summary.get("skippedTests") != 0:
        raise RuntimeError("Expected exactly one passing real-model test without skips")


if __name__ == "__main__":
    main()
