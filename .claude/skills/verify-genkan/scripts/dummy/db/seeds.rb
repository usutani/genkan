# 何度投入しても増えない。更新のときにシードを投入したかは、版のメモの有無で分かる
[ "シードのメモ", "シードのメモ 版#{Rails.root.join("VERSION").read.strip}" ].each { Memo.find_or_create_by!(body: it) }
