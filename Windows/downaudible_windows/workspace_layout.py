"""A workspace that wraps to its viewport and scrolls when controls need more room."""

import wx


class WorkspacePanel(wx.ScrolledWindow):
    def __init__(self, parent, **kwargs):
        super().__init__(parent, style=wx.HSCROLL | wx.VSCROLL | wx.TAB_TRAVERSAL, **kwargs)
        self.SetScrollRate(self.FromDIP(16), self.FromDIP(16))
        self.Bind(wx.EVT_SIZE, self.resize_content)

    def set_content(self, layout):
        self.SetSizer(layout)
        self.SetAutoLayout(False)

    def resize_content(self, event):
        self.Layout()
        event.Skip()

    def Layout(self):
        layout = self.GetSizer()
        if layout is None:
            return False
        width, height = self.GetSize()
        # Measure at the new viewport width before extending the scrolling area.
        # Otherwise native wrapping sizers retain the old, wider virtual width.
        layout.SetDimension(self.CalcScrolledPosition((0, 0)), (width, height))
        minimum = layout.GetMinSize()
        if minimum.height > height:
            width = max(1, width - wx.SystemSettings.GetMetric(wx.SYS_VSCROLL_X, self))
            layout.SetDimension(self.CalcScrolledPosition((0, 0)), (width, height))
            minimum = layout.GetMinSize()
        self.SetVirtualSize((max(width, minimum.width), max(height, minimum.height)))
        return super().Layout()
