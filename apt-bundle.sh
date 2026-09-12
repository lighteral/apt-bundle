#!/bin/bash
PKG=$1

if [ -z $PKG ]; then
    echo "Usage: apt-bundle <package-name-to-install>"
    exit 1
fi

TARGET_DIR=/Programs/${PKG}.xec
echo Initializing isolated compilation layout for: ${PKG}
mkdir -p ${TARGET_DIR}/app
mkdir -p ${TARGET_DIR}/profile

TMP_WORKSPACE=$(mktemp -d)
chmod 777 $TMP_WORKSPACE
cd $TMP_WORKSPACE || exit 1

echo Gathering dependency list...
# Filter out common problematic virtual packages that cause apt-get download to crash
DEPS=$(apt-rdepends $PKG 2>/dev/null | awk 'NF==1' | sort -u)

echo Downloading and unpacking dependencies...
for DEP in $DEPS; do
    # Try downloading the individual package. If it's a virtual package, it will gracefully skip.
    if apt-get download $DEP 2>/dev/null; then
        # Unpack whatever was successfully downloaded straight into the app directory
        for deb in *.deb; do
            if [ -f $deb ]; then
                dpkg-deb -x $deb ${TARGET_DIR}/app 2>/dev/null
                rm $deb
            fi
        done
    fi
done

rm -rf $TMP_WORKSPACE

echo Searching for application binary...
# Look for a binary matching the package name exactly first
BINARY_PATH=$(find ${TARGET_DIR}/app/usr/bin ${TARGET_DIR}/app/bin -type f -name $PKG -executable 2>/dev/null | head -n 1)

# Fallback to the first executable found if an exact name match doesn't exist
if [ -z $BINARY_PATH ]; then
    BINARY_PATH=$(find ${TARGET_DIR}/app/usr/bin ${TARGET_DIR}/app/bin -type f -executable 2>/dev/null | head -n 1)
fi

if [ -z $BINARY_PATH ]; then
    echo Extraction complete, but no binary detected.
    exit 1
fi

BINARY_NAME=$(basename $BINARY_PATH)
echo Found Main Binary: $BINARY_NAME

echo Injecting absolute environmental variables...
cat << 'INNER_EOF' > ${TARGET_DIR}/AppRun
#!/bin/bash
HERE=$(dirname $(readlink -f ${BASH_SOURCE}))
export HOME=$HERE/profile
export XDG_CONFIG_HOME=$HERE/profile/.config
export XDG_DATA_HOME=$HERE/profile/.local/share
export XDG_CACHE_HOME=$HERE/profile/.cache
export LD_LIBRARY_PATH=$HERE/app/usr/lib:$HERE/app/usr/lib/x86_64-linux-gnu:$HERE/app/lib:$HERE/app/lib/x86_64-linux-gnu:$LD_LIBRARY_PATH
export PATH=$HERE/app/usr/bin:$HERE/app/bin:$PATH
EXEC_BIN=$(find $HERE/app -type f -name BINARY_PLACEHOLDER -executable | head -n 1)
exec $EXEC_BIN $@
INNER_EOF

sed -i s/BINARY_PLACEHOLDER/${BINARY_NAME}/g ${TARGET_DIR}/AppRun
chmod +x ${TARGET_DIR}/AppRun
echo Success! Clean bundle constructed at: ${TARGET_DIR}