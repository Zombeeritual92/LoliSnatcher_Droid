package com.noaisu.loliSnatcher.wallpaper

import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** Quick Settings tile: tap for the next wallpaper image. */
class WallpaperTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        val tile = qsTile ?: return
        val ready = BooruWallpaperService.isActive(this) && WallpaperRepository.getPlaylist(this).isNotEmpty()
        tile.state = if (ready) Tile.STATE_INACTIVE else Tile.STATE_UNAVAILABLE
        tile.updateTile()
    }

    override fun onClick() {
        super.onClick()
        if (WallpaperRepository.getPlaylist(this).isEmpty()) return
        WallpaperRepository.advance(this, force = true)
        // brief "active" flash as feedback
        qsTile?.let {
            it.state = Tile.STATE_ACTIVE
            it.updateTile()
            it.state = Tile.STATE_INACTIVE
            it.updateTile()
        }
    }
}
