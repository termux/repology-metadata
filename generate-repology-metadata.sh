#!/usr/bin/env bash
#
#  Script for generating metadata for Repology in json format.
#
#  Copyright 2018 Fredrik Fornwall <fredrik@fornwall.net> @fornwall
#  Copyright 2022 Henrik Grimler <grimler@termux.org>
#  Copyright 2022 Yaksh Bariya <yakshbari4@gmail.com>
#
#  Licensed under the Apache License, Version 2.0 (the "License");
#  you may not use this file except in compliance with the License.
#  You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
#  Unless required by applicable law or agreed to in writing, software
#  distributed under the License is distributed on an "AS IS" BASIS,
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#  See the License for the specific language governing permissions and
#  limitations under the License.
#

set -e

TERMUX_PACKAGES_DIR=$(realpath $1)
export TERMUX_ARCH=aarch64
export TERMUX_ARCH_BITS=64
. $TERMUX_PACKAGES_DIR/scripts/properties.sh

pushd $TERMUX_PACKAGES_DIR > /dev/null
repo_url="$(git config --get remote.origin.url)"
popd > /dev/null

# Convert to normal https url if it starts with git@
if [ "${repo_url:0:4}" == "git@" ]; then
	repo_url="$(echo $repo_url|sed  -e 's%:%/%g' -e 's%git@%https://%g' )"
fi

# Remove ending '.git' from repo_url
if [ "${repo_url: -4}" = ".git" ]; then
	repo_url="${repo_url::-4}"
fi

github_regex="https://(www\.)?github.com/([a-zA-Z0-9-]*)/([a-zA-Z0-9-]*)"

if [[ ${repo_url} =~ ${github_regex} ]]; then
	repo_raw_url="https://raw.githubusercontent.com/${BASH_REMATCH[2]}/${BASH_REMATCH[3]}"
else
	echo "Error: repo regex didn't match ${repo_url}" > /dev/stderr
	exit 1
fi

exclude_pkgs=""

# Static libraries, data files and documentation are not listed by default.
# A subpackage can override this by setting
# TERMUX_SUBPKG_GENERATE_REPOLOGY_METADATA to "true" or "false".
exclude_subpkg_regex='-(static|data|docs?)$'

print_json_element() {
	entry="$1" # For example "name"
	value="$2" # For example "libandroid-support"
	print_comma="$3"  # boolean, determines whether or not to print trailing ","

	echo -n "    \"${entry}\": \"${value}\""
	print_trailing_comma "$print_comma"
}

print_json_element_special() {
	entry="$1" # for example "auto_updated"
	value="$2" # for example: true, false or null
	print_comma="$3"

	echo -n "    \"${entry}\": ${value}"
	print_trailing_comma "$print_comma"
}

print_json_array() {
	entry="$1"  # for example "depends"
	values="$2" # for example "libandroid-support libc++"
	print_comma="$3" # boolean, determines whether or not to print trailing ","

	echo -n "    \"${entry}\": ["
	if [ -z "$values" ]; then
		echo -n "]"
		print_trailing_comma "$print_comma"
		return
	else
		echo ""
	fi

	local first=true
	for element in $values; do
		if $first; then
			first=false
		else
			echo ","
		fi

		echo -n "      \"$element\""
	done
	echo ""
	echo -n "    ]"
	print_trailing_comma "$print_comma"
}

print_trailing_comma() {
	print_comma="$1" # boolean, determines whether or not to print trailing ","
	if $print_comma; then
		echo ","
	else
		echo ""
	fi
}

# Print the json object for a package or a subpackage. Everything which is
# not passed as an argument is taken from the variables set by build.sh, and
# is therefore shared between a package and its subpackages.
print_package() {
	local name="$1"
	local description="$2"
	local depends="$3" # comma separated, as in TERMUX_PKG_DEPENDS
	local recipe="$4"  # file defining the (sub)package, "build.sh" for packages

	echo "  {"
	print_json_element "name" "$name"
	local version=${TERMUX_PKG_REPOLOGY_METADATA_VERSION:-${TERMUX_PKG_VERSION}}
	print_json_element "version" "${version##*+really}"
	print_json_element "description" "$description"
	print_json_element "homepage" "$TERMUX_PKG_HOMEPAGE"
	if [ -n "$TERMUX_PKG_REPOLOGY_METADATA_CATEGORY" ]; then
		print_json_element "category" "$TERMUX_PKG_REPOLOGY_METADATA_CATEGORY"
	fi

	# sed groups does (respectively):
	#   Remove (optional) versioning, as in TERMUX_PKG_DEPENDS="libfoo (>= 1.0)"
	#   Only print first option in case of "or", as in TERMUX_PKG_DEPENDS="openssh | dropbear"
	#   Replace comma with space
	print_json_array   "depends" "$(sed -e 's@([^)]*)@@g' -e 's@|[^,$]*@,@g' -e 's@ *, *@\n@g' <<<$depends | \
		grep -Fvx "$exclude_pkgs" | xargs)"

	if [ "$TERMUX_PKG_SRCURL" != "" ]; then
		print_json_element "srcurl" "$TERMUX_PKG_SRCURL"
	fi
	print_json_element "maintainer" "$TERMUX_PKG_MAINTAINER"

	local _COMMIT=$(git log -n1 --format=%h .)
	local recipe_full_name=$(git ls-files --full-name "$recipe")

	print_json_element "package_sources_url" "${repo_url}/tree/${_COMMIT}/$(dirname ${recipe_full_name})"
	print_json_element "package_recipe_url" "${repo_url}/blob/${_COMMIT}/${recipe_full_name}"
	print_json_element "package_recipe_url_raw" "${repo_raw_url}/${_COMMIT}/${recipe_full_name}"
	local patches=$(git ls-files --full-name "*.patch" "*.patch32" "*.patch64" "*.patch.beforehostbuild" "*.diff")
	print_json_array "package_patch_urls" "$(for p in $patches; do echo $repo_url/blob/${_COMMIT}/$p; done)"
	print_json_array "package_patch_raw_urls" "$(for p in $patches; do echo $repo_raw_url/${_COMMIT}/$p; done)"
	# last printed entry needs to have "false" as third argument to avoid trailing ","
	print_json_element_special "auto_updated" "$TERMUX_PKG_AUTO_UPDATE" false

	echo -n "  }"
}

# Must be run in a subshell, after build.sh of the parent has been sourced.
check_subpackage() {
	local parent="$1"
	local recipe="$2"
	local name="${recipe%.subpackage.sh}"

	# TERMUX_SUBPKG_INCLUDE may read files which only exist during a
	# build, so silence errors from sourcing the file.
	. "./$recipe" > /dev/null 2>&1

	local generate="$TERMUX_SUBPKG_GENERATE_REPOLOGY_METADATA"
	if [ -z "$generate" ] && [[ "$name" =~ $exclude_subpkg_regex ]]; then
		generate=false
	fi
	[ "$generate" = false ] && return

	# Same logic as in termux-packages' termux_create_debian_subpackages
	local depend_on_parent="$TERMUX_SUBPKG_DEPEND_ON_PARENT"
	if [[ " ${TERMUX_PKG_DEPENDS//,/ } " != *" $name "* ]]; then
		: "${depend_on_parent:=true}"
	fi

	local depends="$TERMUX_SUBPKG_DEPENDS"
	case "$depend_on_parent" in
		true|unversioned) depends+=", $parent";;
		deps)             depends+=", $TERMUX_PKG_DEPENDS";;
	esac

	echo ","
	print_package "$name" "$TERMUX_SUBPKG_DESCRIPTION" "$depends" "$recipe"
}

check_package() {
	# Avoid ending on errors such as $(which prog)
	# where prog is not installed.
	set +e

	local path=$1
	pushd $path > /dev/null
	local pkg=${path##*/}

	TERMUX_PKG_MAINTAINER="Termux members @termux"
	TERMUX_PKG_API_LEVEL=24
	TERMUX_PKG_AUTO_UPDATE=false
	. build.sh

	local pkg_name="${TERMUX_PKG_REPOLOGY_METADATA_NAME:-${pkg}}"
	print_package "$pkg_name" \
		"$TERMUX_PKG_DESCRIPTION" "$TERMUX_PKG_DEPENDS" "build.sh"

	local subpackage
	for subpackage in *.subpackage.sh; do
		[ -f "$subpackage" ] || continue
		# The package may already be listed under the name of one of its
		# subpackages, as libmagic is listed as "file".
		[ "${subpackage%.subpackage.sh}" = "$pkg_name" ] && continue
		( check_subpackage "$pkg" "$subpackage" )
	done

	popd > /dev/null
}

if [ $# -eq 0 ]; then
	echo "Usage: generate-repology-metadata.sh [./path/to/termux-packages]"
	echo "Generate package metadata for Repology."
	exit 1
fi

echo "["
FIRST=yes
repo_paths=$(jq --raw-output 'del(.pkg_format) | keys | .[]' $TERMUX_PACKAGES_DIR/repo.json)

exclude_pkgs=$'\n'"$(env -C $TERMUX_PACKAGES_DIR grep -rlE '^TERMUX_PKG_GENERATE_REPOLOGY_METADATA=false$' ${repo_paths[@]} --include=build.sh | \
	sed -E 's@.*/([^/]+)/build\.sh@\1@')"$'\n'

# Subpackages of excluded packages are not listed either, so drop them
# from "depends" as well.
for repo_path in ${repo_paths[@]}; do
	for pkg in $exclude_pkgs; do
		for subpackage in $TERMUX_PACKAGES_DIR/$repo_path/$pkg/*.subpackage.sh; do
			[ -f "$subpackage" ] || continue
			exclude_pkgs+="$(basename $subpackage .subpackage.sh)"$'\n'
		done
	done
done

for repo_path in ${repo_paths[@]}; do
	package_paths=($TERMUX_PACKAGES_DIR/$repo_path/*)
	for package_path in "${package_paths[@]}"; do
		[[ $'\n'"$exclude_pkgs"$'\n' == *$'\n'"${package_path##*/}"$'\n'* ]] && continue
		if [ "$FIRST" = "yes" ]; then
			FIRST=no
		else
			echo ","
		fi
		( check_package $package_path )
	done
	FIRST=no
done
echo ""
echo "]"
