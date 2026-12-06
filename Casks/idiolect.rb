cask "idiolect" do
  version "0.1.0"
  sha256 "63d3f871445441bb0cb96ce1b2bc2268f7e262a0086ac084904ff63f3ef829c8"

  url "https://github.com/CREE1116/idiolect/releases/download/v#{version}/Idiolect-#{version}-macos-arm64.zip"
  name "Idiolect"
  desc "Local-first macOS Push-to-Talk personalized speech-to-text (Swift 6 + Rust + MLX)"
  homepage "https://cree1116.github.io/idiolect/"

  depends_on macos: ">= :sequoia"
  depends_on arch: :arm64

  app "Idiolect.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Idiolect.app"],
                   sudo: false
  end

  zap trash: [
    "~/Library/Application Support/Idiolect",
    "~/Library/Preferences/com.leejongmin.idiolect.plist",
  ]
end
