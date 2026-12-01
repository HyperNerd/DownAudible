"""Keep native dialogs within the display and their controls reachable."""

import wx
from wx.lib.wordwrap import wordwrap


def _work_area(window):
    return wx.Display(window).GetClientArea()


def _bound_size(window, size, work):
    margin = window.FromDIP(24)
    return (
        min(size[0], max(1, work.width - margin)),
        min(size[1], max(1, work.height - margin)),
    )


def _keep_on_display(window, work):
    x, y = window.GetPosition()
    width, height = window.GetSize()
    position = (max(work.x, min(x, work.right - width + 1)),
                max(work.y, min(y, work.bottom - height + 1)))
    if (x, y) != position:
        window.SetPosition(position)


def place_window(window, preferred, minimum, *, parent=None):
    """Size a window in device-independent pixels and fit it on its parent's display."""
    parent = parent or window.GetParent()
    work = _work_area(parent or window)
    size = _bound_size(window, window.FromDIP(preferred), work)
    minimum = window.FromDIP(minimum)
    window.SetMinSize((min(size[0], minimum[0]), min(size[1], minimum[1])))
    window.SetSize(size)
    if parent:
        window.CentreOnParent()
    _keep_on_display(window, work)


def constrain_window(window, minimum):
    """Reapply the limits after the native DPI or display change has finished."""
    if not window or window.IsBeingDeleted() or window.IsIconized():
        return
    work = _work_area(window)
    size = _bound_size(window, window.GetSize(), work)
    minimum = window.FromDIP(minimum)
    window.SetMinSize((min(size[0], minimum[0]), min(size[1], minimum[1])))
    if not (window.IsMaximized() or window.IsFullScreen()):
        if tuple(window.GetSize()) != size:
            window.SetSize(size)
        _keep_on_display(window, work)


class DialogLayout:
    """A scrollable form above a fixed row of dialog actions."""

    def __init__(self, dialog, preferred_size, minimum_size):
        self.dialog = dialog
        self.preferred_size = preferred_size
        self.minimum_size = minimum_size
        style = wx.HSCROLL | wx.VSCROLL | wx.BORDER_NONE | wx.TAB_TRAVERSAL
        self.body = wx.ScrolledWindow(dialog, style=style)
        self.body.SetMinSize((1, 1))
        self.labels = {}

    def wrap(self, label):
        self.labels[label] = (label.GetLabel(), label.GetLabel())

    def install(self, form, footer):
        self.body.SetSizer(form)
        self._set_scroll_rate()
        margin = self.dialog.FromDIP(12)
        layout = wx.BoxSizer(wx.VERTICAL)
        self.body_item = layout.Add(self.body, 1, wx.EXPAND | wx.ALL, margin)
        self.footer_item = layout.Add(footer, 0, wx.EXPAND | wx.LEFT | wx.RIGHT | wx.BOTTOM, margin)
        self.dialog.SetSizer(layout)
        place_window(self.dialog, self.preferred_size, self.minimum_size)
        self.dialog.Layout()
        self.refresh()
        self._fit_initial_content()
        self.body.Bind(wx.EVT_SIZE, self._on_body_size)
        self.dialog.Bind(wx.EVT_DPI_CHANGED, self._on_dpi_changed)
        self.dialog.Bind(wx.EVT_DISPLAY_CHANGED, self._on_dpi_changed)

    def refresh(self):
        # Reserve room for a vertical scrollbar so wrapping is stable as it appears.
        scrollbar = wx.SystemSettings.GetMetric(wx.SYS_VSCROLL_X, self.body)
        width = max(1, self.body.GetSize().width - max(0, scrollbar))
        for label, (source, last_rendered) in self.labels.items():
            current = label.GetLabel()
            if current != last_rendered:
                source = current
            dc = wx.ClientDC(label)
            dc.SetFont(label.GetFont())
            rendered = wordwrap(source, width, dc)
            label.SetLabel(rendered)
            self.labels[label] = (source, rendered)
        self.body.FitInside()
        self.body.Layout()

    def reveal(self, control):
        # Native focus scrolling may skip a control that is wider than the viewport.
        body = self.body
        step = body.GetScrollPixelsPerUnit()[1]
        if not step:
            return
        rect = control.GetScreenRect()
        top = body.ScreenToClient(rect.GetTopLeft()).y
        height = body.GetClientSize().height
        current = body.GetViewStart()[1]
        if top < 0 or rect.height > height:
            body.Scroll(-1, max(0, current + top // step))
        elif top + rect.height > height:
            distance = top + rect.height - height
            body.Scroll(-1, current + (distance + step - 1) // step)

    def _fit_initial_content(self):
        dialog = self.dialog
        work = _work_area(dialog.GetParent() or dialog)
        width, height = dialog.GetSize()
        body_size = self.body.GetClientSize()
        form_size = self.body.GetSizer().GetMinSize()
        footer_min = self.footer_item.GetMinSize()
        size = _bound_size(dialog, (max(width, footer_min.width),
                                    height + max(0, form_size.height - body_size.height)), work)
        if size != (width, height):
            dialog.SetSize(size)
            _keep_on_display(dialog, work)
            dialog.Layout()
            self.refresh()

    def _set_scroll_rate(self):
        step = max(1, self.body.FromDIP(16))
        self.body.SetScrollRate(step, step)

    def _on_body_size(self, event):
        event.Skip()
        self.refresh()

    def _on_dpi_changed(self, event):
        event.Skip()
        wx.CallAfter(self._update_display_size)

    def _update_display_size(self):
        dialog = self.dialog
        if not dialog or dialog.IsBeingDeleted():
            return
        constrain_window(dialog, self.minimum_size)
        margin = dialog.FromDIP(12)
        self.body_item.SetBorder(margin)
        self.footer_item.SetBorder(margin)
        self._set_scroll_rate()
        dialog.Layout()
        self.refresh()
