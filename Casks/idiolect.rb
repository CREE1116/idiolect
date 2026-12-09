cask "idiolect" do
  version "0.5.7"
  sha256 "b9f2f01f85b59060347c7091a1bebe34a8db91e6a42830daa64829a277e6120d"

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
