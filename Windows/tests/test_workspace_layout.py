"""Check toolbar wrapping and viewport overflow with native controls."""

import unittest

try:
    import wx
except ImportError:
    wx = None


@unittest.skipIf(wx is None, "Requires the Windows application runtime or wxPython")
class WorkspaceLayoutTests(unittest.TestCase):
    def test_toolbar_reflows_when_the_window_shrinks_and_grows(self):
        from downaudible_windows.workspace_layout import WorkspacePanel

        application = wx.GetApp() or wx.App(False)
        frame = wx.Frame(None)
        self.addCleanup(frame.Destroy)
        application.SetTopWindow(frame)
        workspace = WorkspacePanel(frame)
        controls = [wx.Button(workspace, label=label) for label in ("Open", "Add", "Remove")]
        toolbar = wx.WrapSizer(wx.HORIZONTAL, wx.REMOVE_LEADING_SPACES)
        for control in controls:
            control.SetMinSize(workspace.FromDIP((98, 28)))
            toolbar.Add(control, 0, wx.RIGHT | wx.BOTTOM, workspace.FromDIP(4))
        layout = wx.BoxSizer(wx.VERTICAL)
        layout.Add(toolbar, 0, wx.EXPAND)
        workspace.set_content(layout)
        frame.Show()

        wide = workspace.FromDIP((380, 130))
        workspace.SetSize(wide)
        workspace.Layout()
        self.assertEqual(len({control.GetPosition().y for control in controls}), 1)
        self.assertEqual(workspace.GetVirtualSize(), workspace.GetClientSize())

        workspace.SetSize(workspace.FromDIP((175, 45)))
        workspace.Layout()
        self.assertEqual(len({control.GetPosition().y for control in controls}), 3)
        self.assertGreater(workspace.GetVirtualSize().height, workspace.GetClientSize().height)
        self.assertEqual(workspace.GetVirtualSize().width, workspace.GetClientSize().width)

        workspace.SetSize(wide)
        workspace.Layout()
        self.assertEqual(len({control.GetPosition().y for control in controls}), 1)
        self.assertEqual(workspace.GetVirtualSize(), workspace.GetClientSize())
