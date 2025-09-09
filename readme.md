# Scan for Compromised npm Packages (Sep 2025 Attack)

This repository contains a professional shell script to audit your JavaScript/TypeScript projects for signs of the September 2025 npm supply-chain compromise.
In this attack, 18+ popular npm packages (including chalk, debug, and ansi-styles) were hijacked and republished with malicious code designed to drain crypto wallets and tamper with Web3 transactions.

## 🚨 Why This Script?

- Detects if your project directly or indirectly depends on the compromised versions.

- Works with npm, yarn (classic & berry), and pnpm.

- Scans across:

`node_modules/`

`package-lock.json`, `yarn.lock`, `pnpm-lock.yaml`

`npm ls`, `yarn list`, `pnpm list` trees

- Produces a clear, color-coded report with package name, bad version, found version, and source.

## 🔍 Targeted Packages & Versions

The attack specifically compromised the following versions:

```
backslash@0.2.1
chalk@5.6.1
chalk-template@1.1.1
color-convert@3.1.1
color-name@2.0.1
color-string@2.1.1
wrap-ansi@9.0.1
supports-hyperlinks@4.1.1
strip-ansi@7.1.1
slice-ansi@7.1.1
simple-swizzle@0.2.3
is-arrayish@0.3.3
error-ex@1.3.3
has-ansi@6.0.1
ansi-regex@6.2.1
ansi-styles@6.2.2
supports-color@10.2.1
proto-tinker-wc@1.8.7
debug@4.4.2
```
## ⚡ Installation

Clone this repo or copy the script into your project root:

```
curl -O https://example.com/scan-compromised.sh
chmod +x scan-compromised.sh
```

💡 For best results, install jq (and yq if you use pnpm).

```
# Ubuntu/Debian
sudo apt-get update && sudo apt-get install -y jq yq

# macOS (Homebrew)
brew install jq yq
```

## ▶️ Usage

From your project root:

```
./scan-compromised.sh
```
### Example Output (Safe)

```
Scanning for compromised packages (Sep 2025) in: /my/project
✅ No exact matches to the compromised versions were found.
```

### Example Output (Infected)

```
⚠️  FOUND potential matches (exact version = compromised):

Package                 | BadVer     | FoundVer   | Source             | Path/Ref
------------------------+------------+------------+--------------------+-----------------------------
chalk                   | 5.6.1      | 5.6.1      | package-lock.json  | package-lock.json
debug                   | 4.4.2      | 4.4.2      | node_modules       | node_modules/debug
```
## 🛡️ Next Steps if You’re Affected

1. Immediately remove/replace the compromised versions.

Pin a safe version in `package.json` and regenerate lockfiles.

2. Run:

```
npm dedupe && npm install
# or
yarn install --check-files
# or
pnpm install --lockfile-only
```

3. Review your project for any suspicious wallet or Web3 logic.

4. If you signed crypto transactions recently, verify them via clear-signing on hardware wallets.

5. Consider integrating supply-chain security tools (e.g. Semgrep, Socket.dev) in your CI/CD pipelines.

## ✅ CI/CD Integration

You can run the script inside your pipelines and fail the build if any compromised versions are found:

```
./scan-compromised.sh || exit 1
```

## 📌 Disclaimer

This script checks only for the known compromised versions from the September 2025 npm attack.
Always monitor official advisories, upgrade to patched versions, and use hardware wallets for sensitive crypto operations.



