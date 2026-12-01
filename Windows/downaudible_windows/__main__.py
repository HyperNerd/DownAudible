import os

if __name__ == "__main__":
    if os.name == "nt":
        import ctypes

        # The launcher and the Python GUI run in separate Windows processes.
        set_dpi_awareness = getattr(ctypes.windll.user32, "SetProcessDpiAwarenessContext", None)
        if set_dpi_awareness is not None:
            per_monitor_v2 = ctypes.c_void_p(-4)
            set_dpi_awareness(per_monitor_v2)

    from .app import main

    main()
