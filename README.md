# LyricLockscreen

在 iOS 17 锁屏上显示 Apple Music 同步歌词。歌词位于时钟和紧凑播放器之间，随播放进度自动滚动，背景取自当前专辑封面。原文、和声与译文分开显示，时钟、日期和播放器沿用系统布局。

支持已越狱的 **iOS 17** 设备。已在 iPhone 15 Pro（iOS 17.3.1，Rootless）上验证未解锁时的歌词显示与换句。插件依赖系统私有接口，其他设备、系统小版本和越狱环境的表现可能不同。

## 在 Sileo 安装

1. 在 Sileo 的「软件源」中添加 [https://repo.xpwn.cn/](https://repo.xpwn.cn/)，刷新软件源。
2. 搜索 **LyricLockscreen**，安装与越狱环境匹配的版本。按提示重新加载 SpringBoard，再重新打开「音乐」。
3. 在 Apple Music 播放有同步歌词的歌曲，锁屏后唤醒屏幕。若正在显示大封面，轻点封面切回紧凑播放器。

## 使用

- **切换视图**　轻点播放器里的专辑缩略图展开大封面，再点大封面返回歌词。歌词区域不接管手势，不能手动拖动歌词。
- **播放和切歌**　有逐字时间的歌词会随演唱进度高亮，只有整句时间的歌词按句高亮。切歌后自动获取新歌歌词，译文可能稍后出现。
- **查看通知**　有通知或空间较小时，歌词折叠为当前句。空间足够时保留译文，空间过小则暂时隐藏歌词。清除通知后会按可用高度恢复。
- **始终显示**　在支持常亮显示的设备上，屏幕变暗后按句更新，停用连续逐字动画。实际刷新频率由系统控制。

歌词只在竖屏锁屏主页、紧凑播放器可见且有足够空间时显示。输入密码时会隐藏。没有 Apple Music 曲库标识的本地音频、没有同步歌词的歌曲和其他播放器不在支持范围内。

## 歌词与数据来源

原文及时间轴来自 Apple Music。插件优先使用歌词中已有的译文，并在设备上运行 [TransLyric 的匹配代码](LLTranslation.m)，无需另装 TransLyric。缺少译文时，插件可能向 Apple 查询其他地区的曲目信息，并用歌名、艺人名或专辑名向 QQ 音乐和网易云音乐检索歌词。歌曲版本、分句及来源覆盖率都会影响结果，未匹配的句子保留原文。

当前歌曲的标识、同步歌词、封面缩略图和可用的静态背景通过「音乐」的本机缓存传给 SpringBoard。系统底图不可用时，插件从封面提取主色生成静态背景，颜色可能与「音乐」略有差异。匹配结果暂存在内存中。获取歌词、封面和补充译文可能需要网络。TransLyric 的许可随包提供，见 [TransLyric-LICENSE](layout/usr/share/doc/com.rick.lyriclockscreen/TransLyric-LICENSE)。

## 本地构建与测试

在 macOS 上准备 Xcode（Clang 和 Swift）、支持 RootHide 的 Theos、iPhoneOS 16.5 SDK、`ldid` 和 `dpkg`。设置 `THEOS`，将 SDK 放入 Theos 的 `sdks` 目录。将 TransLyric 源码放在相邻的 `../TransLyric` 目录，其他位置可通过 `TRANSLYRIC_DIR` 指定。依赖仓库与固定提交见 [构建工作流](.github/workflows/publish-apt.yml)。

在项目根目录运行离线测试并构建 Rootless 包。

```sh
export TRANSLYRIC_DIR="../TransLyric"
sh Tests/run.sh
make clean THEOS_PACKAGE_SCHEME=rootless
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

构建产物位于 `packages/`。切换打包方式时，两条 `make` 命令应使用相同的参数。每个包内的动态库都包含 `arm64` 和 `arm64e` 两个切片。

| 越狱环境 | Theos 参数 | Debian 架构 |
| --- | --- | --- |
| Rootful | `THEOS_PACKAGE_SCHEME=` | `iphoneos-arm` |
| Rootless | `THEOS_PACKAGE_SCHEME=rootless` | `iphoneos-arm64` |
| RootHide | `THEOS_PACKAGE_SCHEME=roothide` | `iphoneos-arm64e` |

GitHub Actions 在推送到 `main` 或手动触发时运行测试，构建并校验三份安装包。仅 `main` 上的运行会进入发布步骤，随后核对软件源索引与下载文件。离线测试范围、真机记录和待验证项见 [锁屏显示与动画分析](LOCKSCREEN.md)。
