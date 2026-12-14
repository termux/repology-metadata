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

cd $TERMUX_PACKAGES_DIR
. $TERMUX_PACKAGES_DIR/scripts/properties.sh
repo_url="$(git config --get remote.origin.url)"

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
		if [[ "$first" == "true" ]]; then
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
	if [[ "$print_comma" != "false" ]] ; then
		echo ","
	else
		echo ""
	fi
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

	echo "  {"
	print_json_element "name" "${TERMUX_PKG_REPOLOGY_METADATA_NAME:-${pkg}}"
	local version=${TERMUX_PKG_REPOLOGY_METADATA_VERSION:-${TERMUX_PKG_VERSION}}
	print_json_element "version" "${version##*+really}"
	print_json_element "description" "$TERMUX_PKG_DESCRIPTION"
	print_json_element "homepage" "$TERMUX_PKG_HOMEPAGE"
	if [ -n "$TERMUX_PKG_REPOLOGY_METADATA_CATEGORY" ]; then
		print_json_element "category" "$TERMUX_PKG_REPOLOGY_METADATA_CATEGORY"
	fi

	declare -a depends=()
	if [[ -n "$TERMUX_PKG_DEPENDS" ]] ; then
		while IFS= read -r -d ',' dep; do
			dep="${dep//|*/}"  # Only obtain the first option in case of "or" as inn "openssh | dropbear"
			dep="${dep%%(*}"   # Strip optional versioning  as in "openssh (>= 3.0.0)"
			dep="${dep// /}"   # Strip the spaces caused by splitting on comma
			if [[ -n "$dep" && -z ${excluded_map["$dep"]} ]]; then
				depends+=("$dep")
			fi
		done <<< "${TERMUX_PKG_DEPENDS},"
	fi
	print_json_array "depends" "${depends[*]}"

	if [ "$TERMUX_PKG_SRCURL" != "" ]; then
		print_json_element "srcurl" "$TERMUX_PKG_SRCURL"
	fi
	print_json_element "maintainer" "$TERMUX_PKG_MAINTAINER"

	local _COMMIT="${pkg_commits["$pkg"]}"
	local build_sh_full_name="$path/build.sh"

	print_json_element "package_sources_url" "${repo_url}/tree/${_COMMIT}/${build_sh_full_name%/*}"
	print_json_element "package_recipe_url" "${repo_url}/blob/${_COMMIT}/${build_sh_full_name}"
	print_json_element "package_recipe_url_raw" "${repo_raw_url}/${_COMMIT}/${build_sh_full_name}"

	declare -a package_patch_urls=()
	declare -a package_patch_raw_urls=()
	for p in ${patches["$pkg"]}; do
		package_patch_urls+=("$repo_url/blob/${_COMMIT}/$p")
		package_patch_raw_urls+=("$repo_raw_url/${_COMMIT}/$p")
	done

	print_json_array "package_patch_urls" "${package_patch_urls[*]}"
	print_json_array "package_patch_raw_urls" "${package_patch_raw_urls[*]}"
	# last printed entry needs to have "false" as third argument to avoid trailing ","
	print_json_element_special "auto_updated" "$TERMUX_PKG_AUTO_UPDATE" false

	echo -n "  }"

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

declare -A excluded_map
for pkg in $exclude_pkgs; do
	excluded_map["$pkg"]=1
done

declare -A patches
for patch in $(git ls-files --full-name "*.patch" "*.patch32" "*.patch64" "*.patch.beforehostbuild" "*.diff"); do
	for repo_path in ${repo_paths[@]}; do
		[[ "$patch" == "$repo_path/"* ]] || continue
		package_rel_path=${patch#"$repo_path"/}
		package_name=${package_rel_path%%/*}
		patches["$package_name"]+="$patch "
		break
	done
done

declare -A pkg_commits
while IFS=' ' read -r pkg commit; do
	pkg_commits["$pkg"]="$commit"
done < <(
	git log --no-renames --name-only --format="COMMIT %h" -- ${repo_paths[@]} | \
	awk -v repos="${repo_paths[*]}" '
		BEGIN {
			n = split(repos, r, /[[:space:]]+/)
			for (i = 1; i <= n; i++) valid_repo[r[i]] = 1
		}
		/^COMMIT / {
			c = $2
			next
		}
		NF {
			if (split($0, a, "/") >= 3 && (a[1] in valid_repo)) {
				p = a[2]
				if (!(p in seen)) {
					seen[p] = 1
					print p, c
				}
			}
		}
	'
)

for repo_path in ${repo_paths[@]}; do
	package_paths=($repo_path/*)
	for package_path in "${package_paths[@]}"; do
		[[ -n "${excluded_map["${package_path##*/}"]}" ]] && continue
		if [[ "$FIRST" == "yes" ]]; then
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
