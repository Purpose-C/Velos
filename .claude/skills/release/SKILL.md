---
name: release
description: 发布 Velos 新版本：改版本号和更新说明、打包、推送、建 GitHub 发布、安装正式版。作者说「发布」「发新版」时用
---

# 发布 Velos

作者说了「发布」，就是同意推送和建 GitHub 发布；没给版本号时，只有修复升第三位，有新功能升第二位。

1. 确认在 `main`、没有漏提交的改动。
2. 改版本：`Resources/Info.plist` 的 `CFBundleShortVersionString` 和 `CFBundleVersion`（加 1）；`docs/更新说明.md` 最上面加一节；`README.md` 和 `docs/使用说明.md` 里的 dmg 文件名。更新说明写用户感受得到的变化，不写代码细节。
3. `./package.sh`：会先跑单元测试，不通过就停下来修，不要绕过。
4. 提交并推送 `main`。
5. `gh release create vX.Y.Z dist/Velos-X.Y.Z.dmg dist/Velos-X.Y.Z.zip --target main --latest --title "Velos X.Y.Z" --notes-file <这一节更新说明>`
6. 作者要求安装时：用 `hdiutil attach` 挂载刚打好的 dmg，把旧的正式版、测试版和 `build/Velos.app` 移到废纸篓，再 `ditto` 进 `/Applications`，卸载磁盘映像，打开。

完成前核对并在汇报里给出结果：`codesign --verify --deep --strict`、装好的版本号、App 在运行、`gh release view` 里有 dmg 和 zip、GitHub 上的测试通过。

旧的发布不要顺手删，删除要作者单独开口。
