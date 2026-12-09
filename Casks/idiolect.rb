cask "idiolect" do
  version "0.5.2"
  sha256 "24da4fe297e1624af464e50d9d0fbb76a8db9218f90f2d4246ed4c5a7163d390"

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
