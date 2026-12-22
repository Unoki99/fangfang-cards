package com.unoki99.fangfang.desktop

import com.sun.jna.Function
import com.sun.jna.NativeLibrary
import com.sun.jna.Pointer

/** (the Mac) a floating window over full-screen apps too: a full-screen game has a Space of its own, and an ordinary
 *  window, "always on top" or not, stays behind on the desktop's. The window is set to go to every Space, full-screen
 *  ones included (NSWindow's collection behaviour), above other windows (its level), and not to hide when another
 *  program is in front. Through the Objective-C runtime (JNA); Java's own window is reached by its private parts
 *  (the build opens them: build.gradle.kts). Nothing happens on Windows, or when any of it can't be reached */
object MacFloat {
    private val objc: NativeLibrary? by lazy { try { NativeLibrary.getInstance("objc") } catch (_: Throwable) { null } }
    private val sel: Function? by lazy { objc?.getFunction("sel_registerName") }
    private val send: Function? by lazy { objc?.getFunction("objc_msgSend") }

    /** (called on the Mac's own main thread: AppKit stops the program when a window is changed from any other, as
     *  Java's window thread is — that's what happened) */
    private interface MainBlock : com.sun.jna.Callback { fun callback(ctx: Pointer?) }
    private val waiting = java.util.concurrent.ConcurrentLinkedQueue<Long>()
    private val onMain = object : MainBlock {
        override fun callback(ctx: Pointer?) {
            while (true) { val p = waiting.poll() ?: break; try { apply(p) } catch (_: Throwable) {} }
        }
    }
    private val system: NativeLibrary? by lazy { try { NativeLibrary.getInstance("System") } catch (_: Throwable) { null } }

    fun over(w: java.awt.Window) {
        if (!Os.mac) { WinFloat.keepOnTop(w); return }
        try {
            val ptr = nsWindow(w) ?: return
            val sys = system ?: return
            waiting.add(ptr)
            // dispatch_async_f(dispatch_get_main_queue(), NULL, onMain): the main queue is the symbol _dispatch_main_q
            val q = sys.getGlobalVariableAddress("_dispatch_main_q")
            sys.getFunction("dispatch_async_f").invoke(Void.TYPE, arrayOf<Any?>(q, Pointer.NULL, onMain))
        } catch (_: Throwable) {}
    }

    private fun apply(ptr: Long) {
        val win = Pointer(ptr)
        fun s(n: String): Pointer = sel!!.invokePointer(arrayOf<Any>(n))
        // canJoinAllSpaces (1) | stationary (16) | ignoresCycle (64) | fullScreenAuxiliary (256)
        send!!.invoke(Void.TYPE, arrayOf<Any>(win, s("setCollectionBehavior:"), 1L or 16L or 64L or 256L))
        // (NSPopUpMenuWindowLevel: above a full-screen app's own window)
        send!!.invoke(Void.TYPE, arrayOf<Any>(win, s("setLevel:"), 101L))
        send!!.invoke(Void.TYPE, arrayOf<Any>(win, s("setHidesOnDeactivate:"), 0))
    }

    /** the NSWindow behind a Java window (its platform window's pointer) */
    private fun nsWindow(w: java.awt.Window): Long? {
        val accessor = Class.forName("sun.awt.AWTAccessor").getMethod("getComponentAccessor").invoke(null)
        val peer = Class.forName("sun.awt.AWTAccessor\$ComponentAccessor")
            .getMethod("getPeer", java.awt.Component::class.java).invoke(accessor, w) ?: return null
        val pw = Class.forName("sun.lwawt.LWWindowPeer").getMethod("getPlatformWindow").invoke(peer) ?: return null
        var c: Class<*>? = pw.javaClass
        while (c != null) {
            try {
                val f = c.getDeclaredField("ptr"); f.isAccessible = true
                return f.getLong(pw).takeIf { it != 0L }
            } catch (_: NoSuchFieldException) { c = c.superclass }
        }
        return null
    }
}

/** (Windows) a floating window kept over a game: a game in full screen puts itself on top whenever it's in front, and a
 *  window made "always on top" once stays behind it. So it's put back on top every half second (SetWindowPos, without
 *  taking the keyboard from the game) for as long as it's open. A game in exclusive full screen still can't have
 *  anything over it: use its borderless (windowed full screen) mode */
object WinFloat {
    private val user32: NativeLibrary? by lazy { try { NativeLibrary.getInstance("user32") } catch (_: Throwable) { null } }

    fun keepOnTop(w: java.awt.Window) {
        val setPos = user32?.getFunction("SetWindowPos") ?: return
        Thread({
            try {
                while (w.isDisplayable) {
                    val hwnd = com.sun.jna.Native.getWindowPointer(w)
                    // HWND_TOPMOST (-1); SWP_NOSIZE 1 | SWP_NOMOVE 2 | SWP_NOACTIVATE 0x10 | SWP_NOOWNERZORDER 0x200
                    if (hwnd != null && w.isVisible) setPos.invokeInt(arrayOf<Any?>(hwnd, Pointer(-1L), 0, 0, 0, 0, 0x1 or 0x2 or 0x10 or 0x200))
                    Thread.sleep(500)
                }
            } catch (_: Throwable) {}
        }, "keep-on-top").apply { isDaemon = true }.start()
    }
}
