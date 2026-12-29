package com.adfree.adfree_tube

import android.app.SearchManager
import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.provider.BaseColumns

/// Tìm kiếm chung của Android TV hỏi app có gì cho từ khoá này: trả về một dòng "tìm từ này trong
/// MrT Tube"; chọn dòng đó thì app mở và tìm. Chỉ đọc, không chứa dữ liệu của người dùng.
class SearchProvider : ContentProvider() {
    override fun onCreate() = true

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, args: Array<out String>?, sort: String?): Cursor {
        val c = MatrixCursor(arrayOf(
            BaseColumns._ID,
            SearchManager.SUGGEST_COLUMN_TEXT_1,
            SearchManager.SUGGEST_COLUMN_TEXT_2,
            SearchManager.SUGGEST_COLUMN_CONTENT_TYPE,
            SearchManager.SUGGEST_COLUMN_PRODUCTION_YEAR,
            SearchManager.SUGGEST_COLUMN_DURATION,
            SearchManager.SUGGEST_COLUMN_INTENT_ACTION,
            SearchManager.SUGGEST_COLUMN_INTENT_DATA))
        val q = (args?.firstOrNull() ?: uri.lastPathSegment ?: "").trim()
        if (q.isNotEmpty() && q != "search" && q != SearchManager.SUGGEST_URI_PATH_QUERY)
            c.addRow(arrayOf<Any>(1, q, "Tìm trên MrT Tube", "video/mp4", 2026, 240000,
                "android.intent.action.VIEW", "mrttube://search/" + Uri.encode(q)))
        return c
    }

    override fun getType(uri: Uri): String = SearchManager.SUGGEST_MIME_TYPE
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, args: Array<out String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<out String>?) = 0
}
