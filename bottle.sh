#!/bin/zsh
# Packs the Moppy that Homebrew installed with --build-bottle, so nobody else has to build it.
# Usage: bottle.sh <folder for the bottles> <URL they will be downloaded from>
# Also writes the bottles into the tap's formula.
set -e
OUT=$1 URL=$2
FORMULA=$(brew --repository serializer/tap)/Formula/moppy.rb
APP=$(brew --prefix moppy)/Moppy.app/Contents/MacOS/Moppy
VERSION=$(brew list --versions moppy | cut -d' ' -f2)
# One bottle serves every Mac, so it has to run on both processors and on the oldest macOS supported.
for arch in arm64 x86_64; do lipo $APP -verify_arch $arch; done
[ "$(vtool -show-build $APP | awk '$1 == "minos" { print $2 }' | sort -u)" = 14.0 ] || { echo "Moppy wasn't built for macOS 14"; exit 1; }
mkdir -p $OUT; cd $OUT
brew bottle --no-rebuild --skip-relocation serializer/tap/moppy
BUILT=(moppy--$VERSION.*.bottle.tar.gz)
SHA=$(shasum -a 256 $BUILT | cut -d' ' -f1)
# Newer versions of macOS use the bottle for Sonoma too.
cp $BUILT moppy-$VERSION.arm64_sonoma.bottle.tar.gz
mv $BUILT moppy-$VERSION.sonoma.bottle.tar.gz
BLOCK="  bottle do
    root_url \"$URL\"
    sha256 cellar: :any_skip_relocation, arm64_sonoma: \"$SHA\"
    sha256 cellar: :any_skip_relocation, sonoma:       \"$SHA\"
  end
" perl -0pi -e 's/^  bottle do\n.*?^  end\n\n?//ms; s/^(  head .*\n)/$1\n$ENV{BLOCK}/m or die "no head line\n"' $FORMULA
