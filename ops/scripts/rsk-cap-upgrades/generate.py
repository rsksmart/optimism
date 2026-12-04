"""Build the Rootstock variants of the two frozen upgrade bundles from their locked sources."""

import argparse
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile
import tomllib

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BEDROCK = Path("packages/contracts-bedrock")
MANAGER = "src/L2/L2ContractsManager.sol"
NUTS = REPO / "op-core/nuts"


def output(*args, cwd=REPO):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def compile_manager(bedrock):
    subprocess.run(["forge", "build", "--offline", MANAGER], cwd=bedrock, check=True)
    artifact = bedrock / "forge-artifacts/L2ContractsManager.sol/L2ContractsManager.json"
    return json.loads(artifact.read_bytes())["bytecode"]["object"]


def apply_calldata(salt, initcode):
    address = output("cast", "create2", "--salt", salt, "--init-code", initcode).split()[0]
    return output("cast", "calldata", "upgradePredeploys(address)", address)


def generate(fork, lock, work, verify):
    source = (REPO / lock["bundle"]).read_bytes()
    if "sha256:" + hashlib.sha256(source).hexdigest() != lock["hash"]:
        raise ValueError(f"{fork}: upstream bundle differs from its lock")

    paths = [str(BEDROCK / name) for name in ("src", "interfaces", "scripts", "foundry.toml")]
    archive = subprocess.check_output(["git", "archive", lock["commit"], *paths], cwd=REPO)
    with tarfile.open(fileobj=io.BytesIO(archive)) as files:
        files.extractall(work, filter="data")
    bedrock = work / BEDROCK
    (bedrock / "lib").symlink_to(REPO / BEDROCK / "lib", target_is_directory=True)

    bundle = json.loads(source)
    deploy, upgrade = bundle["transactions"][-2:]
    if (deploy["intent"], upgrade["intent"]) != (
        "Deploy L2ContractsManager Implementation", "L2ProxyAdmin Upgrade Predeploys"
    ):
        raise ValueError(f"{fork}: review the new upstream transaction order")
    decoded = json.loads(output("cast", "calldata-decode", "--json", "deploy(bytes32,bytes)", deploy["data"]))
    salt, initcode = decoded["data"] if isinstance(decoded, dict) else decoded
    original = compile_manager(bedrock)
    if not initcode.startswith(original) or apply_calldata(salt, initcode) != upgrade["data"]:
        raise ValueError(f"{fork}: the pinned build must reproduce the embedded manager and its address")
    subprocess.run(["git", "apply", "--unidiff-zero", str(HERE / "preserve-passer.patch")], cwd=work, check=True)
    patched = compile_manager(bedrock) + initcode[len(original):]
    deploy["data"] = output("cast", "calldata", "deploy(bytes32,bytes)", salt, patched)
    upgrade["data"] = apply_calldata(salt, patched)

    dest = NUTS / "bundles/rootstock" / (fork + "_nut_bundle.json")
    result = (json.dumps(bundle, indent=2) + "\n").encode()
    if verify:
        if dest.read_bytes() != result:
            raise ValueError(f"{fork}: committed Rootstock bundle differs from regenerated output")
        print(f"{fork}: Rootstock bundle matches regenerated output")
    else:
        dest.write_bytes(result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--verify", action="store_true", help="compare generated bundles without changing them")
    args = parser.parse_args()
    locks = tomllib.loads((NUTS / "fork_lock.toml").read_text())
    for name in ("karst", "lagoon"):
        with tempfile.TemporaryDirectory() as workdir:
            generate(name, locks[name], Path(workdir), args.verify)
