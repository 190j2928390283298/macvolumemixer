# Building from a Windows PC

## Is Codemagic suitable?

Yes. It runs your build on hosted Apple Silicon Macs, can sign with Developer ID certificates, and
the Mac tools for making and notarising a `.pkg` are all available there. This app has no driver,
so **nothing extra is needed** for driver signing or installation, and no provisioning profile.

- Free allowance for a personal account: 250 macOS M2 minutes a month, according to Codemagic's
  billing documentation in December 2026. Check the current figure. Teams get no free minutes.
- Limits: you get logs and files, not a Mac screen. You can't see or test the app there.
- The build uses Xcode 16.4.

**Alternative:** GitHub Actions, already configured in `.github/workflows/build.yml` (macOS 15
Intel runner, cross-compiling for Apple Silicon). Use either one; both call the same `scripts/build.sh`.

## Step 1: Install tools

Install [Git for Windows](https://git-scm.com/download/win). It includes **Git Bash** and OpenSSL.
All commands below are typed into Git Bash.

## Step 2: Put the code on GitHub

Create an empty repository on github.com, then, inside the unzipped `volume-mixer` folder:

```bash
git init
git add .
git commit -m "Volume Mixer"
git branch -M main
git remote add origin https://github.com/YOUR_NAME/volume-mixer.git
git push -u origin main
```

## Which branch to build

`main` holds the plain mixer (1.0). The retro version with effects (2.0) is on the
`retro-redesign` branch. In Codemagic pick the branch when you start a build; in GitHub Actions use
the branch selector next to **Run workflow**.

## Step 3: First build, no Apple account needed

1. Sign up at [codemagic.io](https://codemagic.io) with GitHub and add the repository. Choose the
   option to use `codemagic.yaml`.
2. Choose **Start new build**, branch `main`, workflow **1 - Test build**.
3. When it finishes, download the artifacts.

Expect the very first build to show compile errors: this code has not been through Xcode yet.
Copy the failing part of the log back to whoever is fixing it, commit the change, and build again.

## Step 4: Signed and notarised release (optional)

Needed only if you want macOS to open the installer without warnings. Requires the
[Apple Developer Program](https://developer.apple.com/programs/) (US$99 a year, local pricing
varies; enrolment can take a while). For one friend, the unsigned build is workable.

### 4a. Make a key and a certificate request

```bash
mkdir ~/signing && cd ~/signing          # keep this OUTSIDE the repository
openssl genrsa -out devid.key 2048
MSYS_NO_PATHCONV=1 openssl req -new -key devid.key -out devid.csr \
  -subj "/emailAddress=you@example.com/CN=Your Name/C=AU"
```

### 4b. Get two certificates

At developer.apple.com › Certificates, Identifiers & Profiles › Certificates › **+**, create each of
these, uploading `devid.csr` both times (choose the G2 Sub-CA if asked):

- **Developer ID Application** (signs the app)
- **Developer ID Installer** (signs the `.pkg`)

Only the Account Holder can create them. With an individual membership that is you.
Download both `.cer` files into `~/signing`.

### 4c. Convert them

The file names below are Apple's usual ones; adjust if yours differ. You will be asked for an
export password: use the same one for both. `-legacy` matters, because macOS can't import the
newer OpenSSL format.

```bash
openssl x509 -inform DER -in developerID_application.cer -out app.pem
openssl x509 -inform DER -in developerID_installer.cer -out installer.pem
openssl pkcs12 -export -legacy -inkey devid.key -in app.pem -out app.p12
openssl pkcs12 -export -legacy -inkey devid.key -in installer.pem -out installer.p12
base64 -w0 app.p12 | clip          # now paste into APP_CERT_P12_BASE64
base64 -w0 installer.p12 | clip    # now paste into INSTALLER_CERT_P12_BASE64
```

### 4d. Make a notarisation key

appstoreconnect.apple.com › Users and Access › Integrations › App Store Connect API › **Team Keys**
(request access first if prompted). Generate a key with the Developer role. Download the `.p8`
(only possible once) and note the **Key ID** and **Issuer ID**.

### 4e. Add the secrets in Codemagic

App settings › Environment variables. Create each in a group named `signing`, marked secret:

| Name | Value |
|---|---|
| `APP_CERT_P12_BASE64` | from 4c |
| `INSTALLER_CERT_P12_BASE64` | from 4c |
| `CERT_PASSWORD` | the export password |
| `ASC_KEY_ID` | Key ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_P8` | the whole contents of the `.p8` file |

For GitHub Actions, add the same names under Settings › Secrets and variables › Actions.

### 4f. Release

Start workflow **2 - Signed and notarised release** by hand, or push a tag (needs Codemagic's
GitHub webhook): `git tag v2.0.0 && git push origin v2.0.0`. The result is
`VolumeMixer-2.0.0.pkg`, signed, notarised and stapled. The build fails if Apple rejects it and
prints Apple's log.

## What the build does (and how to make the .pkg)

`bash scripts/build.sh` on the hosted Mac: runs both test suites, generates the Xcode project,
builds for arm64, checks the minimum OS is 14.3, signs with hardened runtime and the audio-input
entitlement, builds the `.pkg` with `pkgbuild` and `productbuild`, notarises it if credentials
exist, and writes everything to `dist/`:

- `VolumeMixer-<version>[-unsigned].pkg`: the installer
- `VolumeMixer-<version>.app.zip`: the app bundle
- `Uninstall-VolumeMixer.zip`
- `VolumeMixer-xcodeproj.zip`, `SHA256SUMS.txt`

For a Universal (Apple Silicon and Intel) build, set `ARCHS: arm64 x86_64`.
