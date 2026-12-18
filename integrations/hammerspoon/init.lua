-- tocal 全局快捷键（Hammerspoon）
-- 用法：在微信/任何 App 里 ⌘C 复制一段话，然后按 ⌥⌘C，自动写进苹果日历并弹通知。
--
-- 安装：
--   1. brew install hammerspoon
--   2. 把下面这段（或整个文件）合并进 ~/.hammerspoon/init.lua
--   3. 把 tocalPath 改成你 clone 到本机的 tocal.py 路径
--   4. 重载配置：菜单栏 Hammerspoon 图标 -> Reload Config

-- ★ 改成你的实际路径
local tocalPath = os.getenv("HOME") .. "/apple-calendar/tocal.py"

hs.hotkey.bind({"cmd", "alt"}, "c", function()
  hs.task.new("/usr/bin/python3", function(code, stdout, stderr)
    -- 出错时把 stderr 弹出来
    if code ~= 0 then
      local msg = (stderr and #stderr > 0) and stderr or stdout
      hs.alert.show("tocal 出错：\n" .. msg)
    end
  end, {tocalPath, "--clipboard", "--notify"}):start()
end)
