package io.github.ccch1mneyyy.dsh_app

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.github.ccch1mneyyy.dsh_app.islands.IslandsPlugin
import io.github.ccch1mneyyy.dsh_app.runtime.RuntimePlugin
import io.github.ccch1mneyyy.dsh_app.web.WebFilesPlugin

/** Single cached FlutterEngine registering only the minimal tablet shell plugins. */
object DshFlutterEngine {
    const val ENGINE_ID = "dsh-main"

    @Synchronized
    fun getOrCreate(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        cache.get(ENGINE_ID)?.let { return it }
        val appContext = context.applicationContext
        return FlutterEngine(appContext).also { engine ->
            engine.plugins.add(RuntimePlugin())
            engine.plugins.add(IslandsPlugin())
            engine.plugins.add(WebFilesPlugin())
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
            cache.put(ENGINE_ID, engine)
        }
    }
}
