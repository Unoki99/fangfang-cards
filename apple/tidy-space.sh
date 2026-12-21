#!/bin/bash
# 方方詞卡: keeps the space the builds use from growing. Run by install.sh and install-mac.command when they end
# (and any time by hand: bash tidy-space.sh). Takes away only what building made and can make again:
#   - Xcode's build folders for 方方詞卡 (~/Library/Developer/fangfangcards-build*): the search index
#     (Index.noindex: only Xcode's editor uses it), the logs of every build, and the finished apps (already
#     installed or packed into the .ipa); what makes the next build quick (Intermediates) stays
#   - Xcode's own build folders for this project (made when it's opened in Xcode) not used for 7 days
#   - Xcode's files for each iPhone / iPad system version a device had (iOS DeviceSupport): the 2 newest kept
#   - leftover module caches in the Mac's temporary folders, when they're over 1 GB
#   - Gradle (the Mac / Android version's builder): versions of itself and its caches no longer used, old logs;
#     and a setting so it also clears whatever it hasn't used for a week by itself
#   - the Mac version's finished app inside its build folder (it's copied into Applications)
# Then it says how much space building takes (so you'd notice if it grows again).
#   bash tidy-space.sh          tidy and show the sizes
#   bash tidy-space.sh report   only show the sizes
MODE="${1:-tidy}"
DD="$HOME/Library/Developer/fangfangcards-build"
GRADLE_VERSION="8.11.1"

size() { du -sk "$1" 2>/dev/null | cut -f1; }
human() { awk -v k="${1:-0}" 'BEGIN { if (k >= 1048576) printf "%.1f GB", k/1048576; else printf "%d MB", k/1024 }'; }

if [ "$MODE" != "report" ]; then
  # ---- Xcode: 方方詞卡's build folders ----
  for D in "$DD" "$DD"-*; do
    [ -d "$D" ] || continue
    rm -rf "$D/Index.noindex" "$D/Logs" "$D/Build/Products" 2>/dev/null
  done
  # ---- Xcode's own build folders for this project, not used for 7 days ----
  find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 1 -type d -name "FangfangCards-*" -mtime +7 \
       -exec rm -rf {} + 2>/dev/null
  # ---- iOS DeviceSupport: the 2 newest system versions kept ----
  DS="$HOME/Library/Developer/Xcode/iOS DeviceSupport"
  if [ -d "$DS" ]; then
    ls -1t "$DS" 2>/dev/null | tail -n +3 | while IFS= read -r v; do rm -rf "$DS/$v"; done
  fi
  # ---- module caches in the temporary folders, when big ----
  UC="$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null)"
  if [ -n "$UC" ]; then
    for C in "$UC/clang/ModuleCache" "$UC"/org.llvm.clang.*/ModuleCache "$UC/com.apple.DeveloperTools"; do
      [ -d "$C" ] || continue
      [ "$(size "$C")" -gt 1048576 ] && rm -rf "$C"
    done
  fi
  # ---- Gradle ----
  G="$HOME/.gradle"
  if [ -d "$G" ]; then
    # versions of Gradle itself and their caches that aren't the one used now
    for W in "$G/wrapper/dists"/gradle-*; do
      [ -d "$W" ] || continue
      case "$(basename "$W")" in gradle-$GRADLE_VERSION-*) ;; *) rm -rf "$W" ;; esac
    done
    for C in "$G/caches"/[0-9]*; do
      [ -d "$C" ] || continue
      [ "$(basename "$C")" = "$GRADLE_VERSION" ] || rm -rf "$C"
    done
    find "$G/daemon" -name "*.log" -mtime +3 -delete 2>/dev/null
    rm -rf "$G/.tmp" 2>/dev/null
    # Gradle's own clean-up after every build: what it hasn't used for a week goes
    mkdir -p "$G/init.d"
    cat > "$G/init.d/fangfang-cache-cleanup.gradle" <<'EOF'
// 方方詞卡 (tidy-space.sh): Gradle clears what it hasn't used for a while after every build, so its caches don't grow
beforeSettings { settings ->
    settings.caches {
        cleanup = Cleanup.ALWAYS
        releasedWrappers.removeUnusedEntriesAfterDays = 7
        snapshotWrappers.removeUnusedEntriesAfterDays = 7
        downloadedResources.removeUnusedEntriesAfterDays = 14
        createdResources.removeUnusedEntriesAfterDays = 7
    }
}
EOF
  fi
  # ---- the Mac version's build folder: its finished app (the one in Applications is the copy used) ----
  MB="$HOME/Library/Application Support/FangfangCards/src/windows/build"
  rm -rf "$MB/compose/binaries" "$MB/compose/tmp" "$MB/tmp" 2>/dev/null
fi

# ---- how much space building takes ----
echo "建置用的空間："
TOTAL=0
line() {
  local k; k=$(size "$2"); k=${k:-0}
  [ "$k" -gt 0 ] || return
  TOTAL=$((TOTAL + k))
  printf "  %-34s %s\n" "$1" "$(human "$k")"
}
for D in "$DD" "$DD"-*; do [ -d "$D" ] && line "Xcode 建置（$(basename "$D")）" "$D"; done
line "Xcode DerivedData" "$HOME/Library/Developer/Xcode/DerivedData"
line "Xcode Archives" "$HOME/Library/Developer/Xcode/Archives"
line "iOS DeviceSupport" "$HOME/Library/Developer/Xcode/iOS DeviceSupport"
line "模擬器（CoreSimulator）" "$HOME/Library/Developer/CoreSimulator"
line "Gradle" "$HOME/.gradle"
line "Mac 版建置資料夾" "$HOME/Library/Application Support/FangfangCards/src"
line "~/FangfangCards（專案和詞典資料）" "$HOME/FangfangCards"
echo "  合計 $(human "$TOTAL")"
# (Time Machine keeps snapshots of the disk for a day or so; what builds delete stays in them until then and
# shows as 系統資料 meanwhile. macOS takes them away by itself.)
SNAPS=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c "com.apple")
[ "${SNAPS:-0}" -gt 0 ] && echo "  （Time Machine 本機快照 $SNAPS 個：刪掉的檔案在快照裡多留一陣子，算在「系統資料」，macOS 會自己清掉）"
if [ "$TOTAL" -gt 31457280 ]; then
  echo "  注意：超過 30 GB 了：看上面哪一項最大。模擬器的話可以在 Xcode → Settings → Components 刪掉用不到的。"
fi
exit 0
