#pragma once

#define WPP_CONTROL_GUIDS \
    WPP_DEFINE_CONTROL_GUID( \
        KeyboardFilterLabTrace, \
        (a1d09466,3cc4,4df2,aef8,709d45c719ee), \
        WPP_DEFINE_BIT(TRACE_DRIVER) \
        WPP_DEFINE_BIT(TRACE_KEYBOARD) \
    )

#define WPP_LEVEL_FLAGS_LOGGER(lvl, flags) \
    WPP_LEVEL_LOGGER(flags)

#define WPP_LEVEL_FLAGS_ENABLED(lvl, flags) \
    (WPP_LEVEL_ENABLED(flags) && \
     WPP_CONTROL(WPP_BIT_ ## flags).Level >= (lvl))

/*
 * Configuração lida pelo preprocessador WPP.
 *
 * begin_wpp config
 * FUNC TraceEvents(LEVEL, FLAGS, MSG, ...);
 * end_wpp
 */
