# Release notes (draft) — save sync & gamepad remap

## Save sync (Android + Windows)

- **Android:** Google Drive sync now reads the same folder the game uses (`profile/SAVE`). Legacy `profile/save` files are migrated automatically and both folders are scanned when they differ by case.
- **Slots:** Sync includes `SAVE##.PAK` and `GAMEF#.PAK` when present, in addition to `GAME##.PAK` and `HERO##.PAX`.
- **Recovery:** Local conflict backups use shorter filenames to avoid Windows `PathTooLongException` on deep Drive state paths.
- **Anchor:** Upload anchors advance only after a successful Drive upload (unchanged order, documented for QA).

## Gamepad remap

- **Android:** Buttons set to `none` in the launcher no longer fall back to the default layout action.
- **Windows (SacredBild Dual Stick):** Remapped R3 no longer triggers the default UI left-click on button release.

## Testing

```bash
python tools/test_save_sync.py
```

Full two-device Drive sync and hardware gamepad validation remain manual QA steps.