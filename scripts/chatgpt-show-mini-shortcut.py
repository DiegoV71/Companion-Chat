#!/usr/bin/env python3
"""Опциональное управление отдельной привязкой Show Mini."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import stat
import sys
import tempfile


COMMAND = "openAvatarOverlay"
MARKER = {"command": COMMAND, "key": None}


class ConfigError(Exception):
    pass


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ConfigError("Файл содержит повторяющиеся поля JSON.")
        result[key] = value
    return result


def invalid_constant(_):
    raise ConfigError("Файл содержит значение вне формата JSON.")


def read_file(path):
    try:
        metadata = path.lstat()
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(metadata.st_mode):
        raise ConfigError(f"{path.name} должен быть обычным файлом.")
    return path.read_bytes()


def parse_json(raw, description):
    try:
        return json.loads(raw, object_pairs_hook=unique_object, parse_constant=invalid_constant)
    except (ValueError, UnicodeError) as error:
        raise ConfigError(f"{description} содержит некорректный JSON.") from error


def is_binding(entry):
    return (isinstance(entry, dict) and isinstance(entry.get("command"), str)
            and "key" in entry and (entry["key"] is None or isinstance(entry["key"], str)))


def read_bindings(raw):
    if raw is None or not raw.strip():
        return []
    entries = parse_json(raw, "keybindings.json")
    if not isinstance(entries, list) or not all(is_binding(entry) for entry in entries):
        raise ConfigError("Ожидается массив привязок с полями command и key.")
    return entries


def read_backup(path):
    raw = read_file(path)
    if raw is None:
        return None
    backup = parse_json(raw, "Резервная копия")
    if (not isinstance(backup, dict) or backup.get("version") != 1
            or type(backup.get("fileExisted")) is not bool
            or not isinstance(backup.get("entries"), list)
            or not all(isinstance(item, dict) and type(item.get("index")) is int
                       and item["index"] >= 0 and is_binding(item.get("binding"))
                       and item["binding"]["command"] == COMMAND for item in backup["entries"])):
        raise ConfigError("Формат резервной копии не поддерживается.")
    blank_content = backup.get("blankContent")
    if blank_content is not None and (not isinstance(blank_content, str) or blank_content.strip()):
        raise ConfigError("Формат резервной копии не поддерживается.")
    return backup


def sync_directory(path):
    descriptor = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


def atomic_write(path, content, mode=0o600):
    descriptor, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(descriptor, "wb") as stream:
            os.fchmod(stream.fileno(), mode)
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
        sync_directory(path.parent)
    finally:
        Path(temporary).unlink(missing_ok=True)


def atomic_json(path, value, mode=0o600):
    data = json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False)
    atomic_write(path, (data + "\n").encode("utf-8"), mode)


def target_entries(entries):
    return [entry for entry in entries if entry["command"] == COMMAND]


def replace_entries(keymap, snapshot, entries):
    if read_file(keymap) != snapshot:
        raise ConfigError("Файл привязок изменился во время операции. Запустите команду ещё раз.")
    mode = stat.S_IMODE(keymap.stat().st_mode) if snapshot is not None else 0o600
    atomic_json(keymap, entries, mode & 0o777)


def disable(keymap, sidecar, raw, entries, backup):
    current = target_entries(entries)
    if backup is not None:
        if current == [MARKER]:
            return "Утилита уже отключила сочетание Show Mini."
        if current != [item["binding"] for item in backup["entries"]]:
            raise ConfigError("Привязка Show Mini изменилась после сохранения резервной копии.")
    else:
        if any(entry["key"] is None for entry in current):
            return "Явная привязка Show Mini уже отключена."
        previous = [
            {"index": index, "binding": entry} for index, entry in enumerate(entries)
            if entry["command"] == COMMAND
        ]
        backup = {"version": 1, "fileExisted": raw is not None, "entries": previous}
        if raw is not None and not raw.strip():
            backup["blankContent"] = raw.decode("ascii")
        atomic_json(sidecar, backup)

    updated = [entry for entry in entries if entry["command"] != COMMAND]
    insert_at = next((index for index, entry in enumerate(entries) if entry["command"] == COMMAND),
                     len(updated))
    updated.insert(insert_at, MARKER)
    replace_entries(keymap, raw, updated)
    return "Сочетание Show Mini отключено. Перезапустите настольный ChatGPT."


def restore(keymap, sidecar, raw, entries, backup):
    if backup is None:
        return "Активной резервной копии нет."
    current = target_entries(entries)
    previous = [item["binding"] for item in backup["entries"]]
    if current == [MARKER]:
        updated = [entry for entry in entries if entry["command"] != COMMAND]
        for item in sorted(backup["entries"], key=lambda item: item["index"]):
            updated.insert(item["index"], item["binding"])
        if not updated and not backup["fileExisted"]:
            if read_file(keymap) != raw:
                raise ConfigError("Файл привязок изменился во время операции.")
            keymap.unlink()
            sync_directory(keymap.parent)
        elif not updated and "blankContent" in backup:
            if read_file(keymap) != raw:
                raise ConfigError("Файл привязок изменился во время операции.")
            atomic_write(keymap, backup["blankContent"].encode("ascii"),
                         stat.S_IMODE(keymap.stat().st_mode) & 0o777)
        else:
            replace_entries(keymap, raw, updated)
    elif current != previous:
        raise ConfigError("Привязка Show Mini изменилась. Сохранены текущие настройки и резервная копия.")
    sidecar.unlink()
    sync_directory(sidecar.parent)
    return "Прежняя привязка Show Mini восстановлена. Перезапустите настольный ChatGPT."


def status(entries, backup):
    current = target_entries(entries)
    if backup is not None:
        if current == [MARKER]:
            return "Утилита отключила сочетание Show Mini. Резервная копия активна."
        if current == [item["binding"] for item in backup["entries"]]:
            return "Прежняя привязка сохранена в файле. Есть незавершённая операция."
        return "Привязка Show Mini изменена после сохранения резервной копии."
    if any(entry["key"] is None for entry in current):
        return "Явная привязка Show Mini отключена."
    if current:
        return "В файле есть явная привязка Show Mini."
    return "Явного переопределения Show Mini нет. Действуют настройки настольного ChatGPT."


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config-directory", type=Path, help="явно указать каталог keybindings.json")
    parser.add_argument("action", choices=("status", "disable", "restore"))
    options = parser.parse_args()
    action = options.action
    directory = (options.config_directory or Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex"))
    directory = directory.expanduser().resolve()
    keymap = directory / "keybindings.json"
    sidecar = directory / ".companion-chat-show-mini-backup.json"
    try:
        if action == "status":
            print(status(read_bindings(read_file(keymap)), read_backup(sidecar)))
            return 0
        if action == "restore" and not directory.exists():
            print("Активной резервной копии нет.")
            return 0
        directory.mkdir(parents=True, mode=0o700, exist_ok=True)
        lock_path = directory / ".companion-chat-show-mini.lock"
        descriptor = os.open(lock_path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        with os.fdopen(descriptor, "rb") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            raw = read_file(keymap)
            operation = disable if action == "disable" else restore
            print(operation(keymap, sidecar, raw, read_bindings(raw), read_backup(sidecar)))
        return 0
    except (ConfigError, OSError, UnicodeError, ValueError) as error:
        print(error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
