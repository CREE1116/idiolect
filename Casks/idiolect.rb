cask "idiolect" do
  version "0.5.1"
  sha256 "80749749b5bd27ca04b572bd7356f3d09c6b7802e7bb2999f125f3b5626a2bbd"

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
