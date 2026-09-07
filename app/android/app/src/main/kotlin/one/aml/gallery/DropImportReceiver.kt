package one.aml.gallery

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** OneDrop FGS cannot reliably start an Activity; this receiver still copies media in. */
class DropImportReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        DropImportStore.ingest(context, intent)
    }
}
