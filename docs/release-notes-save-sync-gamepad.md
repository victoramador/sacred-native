# Release notes (draft) — save sync & gamepad remap

## Save sync (Android + Windows)

- **Android:** Google Drive sync now reads the same folder the game uses (`profile/SAVE`). Before the game starts or syncs, a legacy `profile/save` folder is renamed or merged into `profile/SAVE` so only one save folder remains; the runtime faults on folders that differ only by case. A legacy file whose name already exists in `SAVE` is kept under `files/legacy-save/`.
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

The script compiles the real Android (`javac` on PATH or `JAVA_HOME`) and Windows (.NET Framework `csc.exe`) SaveSync sources against a fake Drive store. The `save`/`SAVE` merge checks need a case-sensitive filesystem, so they run on Linux CI and are skipped on NTFS.

Full two-device Drive sync and hardware gamepad validation remain manual QA steps.