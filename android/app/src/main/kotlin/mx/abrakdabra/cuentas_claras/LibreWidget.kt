package mx.abrakdabra.cuentas_claras

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews

/**
 * Widget de la pantalla de inicio (CLAUDE.md §5u): "Te queda el 62 %", una
 * barra, "Libre: $9,300 · cobro ≈ 30 oct" y el botón "+ Gasto". El texto lo
 * arma la app (lib/state/home_widget_data.dart) y lo guarda aquí con el
 * canal `cuentas_claras/widget` de MainActivity; el widget solo lo pinta.
 */
class LibreWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, views(context))
        }
    }

    companion object {
        private const val PREFS = "cuentas_claras_widget"
        const val ACTION_NEW_EXPENSE = "mx.abrakdabra.cuentas_claras.NUEVO_GASTO"

        /** Guarda lo que debe mostrar el widget. */
        fun save(context: Context, data: Map<*, *>?) {
            val percent = (data?.get("percent") as? Number)?.toInt() ?: -1
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("title", data?.get("title") as? String)
                .putString("subtitle", data?.get("subtitle") as? String)
                .putInt("percent", percent)
                .putString("level", data?.get("level") as? String)
                .apply()
        }

        /** Vuelve a pintar todos los widgets puestos. */
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, LibreWidget::class.java))
            for (id in ids) {
                manager.updateAppWidget(id, views(context))
            }
        }

        private fun views(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val views = RemoteViews(context.packageName, R.layout.widget_libre)
            views.setTextViewText(
                R.id.widget_title,
                prefs.getString("title", null) ?: "Cuentas Claras",
            )
            views.setTextViewText(
                R.id.widget_subtitle,
                prefs.getString("subtitle", null) ?: "Abre la app para ver cuánto te queda",
            )
            val percent = prefs.getInt("percent", -1)
            if (percent < 0) {
                views.setViewVisibility(R.id.widget_progress, View.GONE)
            } else {
                views.setViewVisibility(R.id.widget_progress, View.VISIBLE)
                views.setProgressBar(R.id.widget_progress, 100, percent, false)
            }
            val color = when (prefs.getString("level", null)) {
                "over" -> R.color.widget_over
                "low" -> R.color.widget_low
                else -> R.color.widget_text
            }
            views.setTextColor(R.id.widget_title, context.getColor(color))

            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val launch = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            val open = Intent(context, MainActivity::class.java).addFlags(launch)
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(context, 0, open, flags),
            )
            val add = Intent(context, MainActivity::class.java)
                .setAction(ACTION_NEW_EXPENSE)
                .addFlags(launch)
            views.setOnClickPendingIntent(
                R.id.widget_add,
                PendingIntent.getActivity(context, 1, add, flags),
            )
            return views
        }
    }
}
