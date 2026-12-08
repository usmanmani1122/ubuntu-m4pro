# In the builder container, sourced by image.sh and update.sh: Aurora Silicon's apt repository, patched for Ubuntu.
# shellcheck shell=bash

# Aurora builds on Debian testing. Some of its packages ask for newer libraries than Ubuntu 26.04 has, but they call
# only functions that Ubuntu's versions have. A patched copy of the repository relaxes these constraints only:
# - aurora-audio: wireplumber 0.5.16 (Ubuntu has 0.5.13).
# - alsa-utils, libspa-0.2-modules: libfftw3-single3 3.3.11 (Ubuntu's 3.3.10 exports every fftwf_ symbol they call).
# - Mesa: libdrm2 and libdrm-amdgpu1 2.4.134 (Ubuntu's 2.4.131 exports every drm and amdgpu function that Mesa calls).
#
#   aurora_repo <release> <url> <sha256> <cache folder> <folder>
# makes <folder>/aurora (the release as published) and <folder>/repo (the patched copy, an unsigned apt repository).
aurora_repo() {
  local release="$1" url="$2" sha256="$3" cache="$4" folder="$5" tarball p
  echo "== Aurora's repository ($release)"
  tarball="$cache/debian-aurora-$release.tar"
  [ -f "$tarball" ] || curl -fL --retry 3 -sS -o "$tarball" "$url"
  echo "$sha256  $tarball" | sha256sum -c --quiet
  aurora_dir="$folder/aurora"
  repo_dir="$folder/repo"
  rm -rf "$aurora_dir" "$repo_dir"
  mkdir -p "$aurora_dir" "$repo_dir"
  tar -xf "$tarball" -C "$aurora_dir"
  cp -a "$aurora_dir/." "$repo_dir/"
  rm -f "$repo_dir/dists/aurora/InRelease" "$repo_dir/dists/aurora/Release.gpg"

  patch_deb aurora-audio 's/^\(Depends:.*\)wireplumber ([^)]*)/\1wireplumber/' 'wireplumber'
  for p in alsa-utils libspa-0.2-modules; do
    if package_fields "$p" | grep -q 'libfftw3-single3 (>= 3\.3\.11)'; then
      patch_deb "$p" 's/libfftw3-single3 (>= 3\.3\.11)/libfftw3-single3 (>= 3.3.10)/' 'libfftw3-single3 (>= 3.3.10)'
    fi
  done
  for p in libgl1-mesa-dri mesa-libgallium mesa-vulkan-drivers libegl-mesa0 libglx-mesa0 libgbm1; do
    if package_fields "$p" | grep -q 'libdrm[-a-z0-9]* (>= 2\.4\.134-3~)'; then
      patch_deb "$p" 's/\(libdrm[-a-z0-9]*\) (>= 2\.4\.134-3~)/\1 (>= 2.4.131)/g' 'libdrm2 (>= 2.4.131)'
    fi
  done
  (
    cd "$repo_dir" || exit 1
    for arch in arm64 all; do
      dpkg-scanpackages -m pool /dev/null 2>/dev/null |
        awk -v arch="$arch" 'BEGIN { RS = ""; ORS = "\n\n" } $0 ~ "\nArchitecture: " arch "\n"' \
          >"dists/aurora/main/binary-$arch/Packages"
      xz -kf "dists/aurora/main/binary-$arch/Packages"
    done
    apt-ftparchive -o APT::FTPArchive::Release::Origin="Aurora Silicon" \
      -o APT::FTPArchive::Release::Label="Aurora, based on Debian testing" -o APT::FTPArchive::Release::Suite=aurora \
      -o APT::FTPArchive::Release::Codename=aurora -o APT::FTPArchive::Release::Architectures="arm64 all" \
      -o APT::FTPArchive::Release::Components=main release dists/aurora >"$folder/Release"
    mv "$folder/Release" dists/aurora/Release
  )
}

packages_file() { cat "$aurora_dir"/dists/aurora/main/binary-{arm64,all}/Packages; }
package_fields() { packages_file | awk -v name="Package: $1" '$0 == name, /^$/'; }
filename_of() { package_fields "$1" | sed -n 's/^Filename: //p' | head -1; }

patch_deb() { # <package> <sed expression> <text that must be in the result>
  local file
  file="$(filename_of "$1")"
  [ -n "$file" ] || { echo "no package $1 in the Aurora repository" >&2; exit 1; }
  rm -rf "$repo_dir.patch-$1"
  dpkg-deb -R "$aurora_dir/$file" "$repo_dir.patch-$1"
  sed -i "$2" "$repo_dir.patch-$1/DEBIAN/control"
  grep -q "$3" "$repo_dir.patch-$1/DEBIAN/control" || { echo "the $1 patch did not apply" >&2; exit 1; }
  dpkg-deb -b "$repo_dir.patch-$1" "$repo_dir/$file" >/dev/null
  echo "patched $1: $(grep '^Depends:' "$repo_dir.patch-$1/DEBIAN/control" | grep -o "$3" | head -1)"
  rm -rf "$repo_dir.patch-$1"
}
