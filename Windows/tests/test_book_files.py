"""Verify durable per-book copies and safe file actions with synthetic files."""

from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase

from downaudible_windows.book_files import (
    can_recycle, inventory, last_backup, link_group, preferred_playable, recycle_group, remove_missing_references,
    replace_group_references, save_output_group, source_associations,
)
from downaudible_windows.state import write_json


class BookFileTests(TestCase):
    def setUp(self):
        workspace = TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.workspace = Path(workspace.name).resolve()
        self.data = self.workspace / "App"
        self.first = self.workspace / "First Archive"
        self.second = self.workspace / "Another Archive"
        self.first.mkdir()
        self.second.mkdir()
        self.owner, self.asin = "example", "DEMO000001"
        self.association = {"account_id": self.owner, "asin": self.asin, "complete": True}

    def file(self, root, name):
        path = root / name
        path.write_bytes(name.encode())
        return path

    def copies(self, settings=None):
        return inventory(self.data, settings or {}, self.owner, self.asin)

    def test_multi_root_inventory_keeps_audio_groups_and_known_companions(self):
        original = self.file(self.first, "Audible original.aax")
        first = self.file(self.second, "Chapter 2.mp3")
        second = self.file(self.second, "Chapter 12.mp3")
        missing = self.first / "Companion.pdf"
        write_json(self.data / "Receipts" / "demo.json", {
            **self.association, "root": str(self.first),
            "groups": {"audio": [str(original)], "pdf": [str(missing)]},
            "sizes": {str(original): original.stat().st_size, str(missing): 128},
            "managed_files": [str(original)],
        })
        m4b = self.file(self.first, "Book.m4b")
        edit = self.file(self.second, "New Edit.m4b")
        save_output_group(self.data, "m4b", self.association, self.first, [m4b])
        save_output_group(self.data, "chapters", self.association, self.second, [first, second])
        save_output_group(self.data, "edit", self.association, self.second, [edit], edited=True)
        copies = self.copies()
        self.assertEqual([group.kind for group in copies], ["audio", "conversion", "conversion", "edited", "pdf"])
        chapters = next(group for group in copies if group.format == "MP3")
        self.assertEqual(chapters.files, (first, second))
        self.assertTrue(chapters.saved)
        self.assertEqual(preferred_playable(copies).files, (m4b,))
        self.assertEqual(copies[-1].status, "Missing")
        self.assertFalse(next(group for group in copies if group.kind == "edited").counts_as_backup)

    def test_unique_source_and_shortened_conversion(self):
        first = self.file(self.second, "Part 1.mp3")
        second = self.file(self.second, "Part 2.mp3")
        unrelated = self.file(self.second, "Another.mp3")
        save_output_group(self.data, "complete", self.association, self.second, [first, second])
        found = source_associations(self.data, {}, [first, unrelated])
        self.assertEqual(len(found), 1)
        self.assertFalse(next(iter(found.values()))["complete"])
        link_group(self.data, "another-profile", self.asin, [first], "linked_audio")
        self.assertEqual(source_associations(self.data, {}, [first]), {})
        partial = self.file(self.first, "Converted Part.m4b")
        save_output_group(self.data, "partial", {**self.association, "complete": False}, self.first, [partial])
        copied = next(group for group in self.copies() if group.files == (partial,))
        self.assertFalse(copied.counts_as_backup)
        self.assertEqual(preferred_playable(self.copies()).files, (first, second))

    def test_recycle_requires_clear_ownership_and_preserves_linked_files(self):
        path = self.file(self.first, "Saved.m4b")
        save_output_group(self.data, "m4b", self.association, self.first, [path])
        managed, = self.copies()
        self.assertTrue(last_backup(managed, self.copies()))
        self.assertTrue(can_recycle(managed, self.data, {}))
        link = link_group(self.data, self.owner, self.asin, [path], "linked_audio")
        self.assertEqual(link, link_group(self.data, self.owner, self.asin, [path], "linked_audio"))
        self.assertFalse(can_recycle(managed, self.data, {}))
        link.unlink()
        self.assertTrue(path.is_file())

        def recycle(file, revision):
            self.assertEqual(file, path)
            self.assertEqual(revision.st_size, len("Saved.m4b"))
            file.unlink()
            return True

        recycle_group(managed, self.data, {}, recycle)
        self.assertFalse(path.exists())
        self.assertEqual(self.copies(), [])

    def test_moved_book_path_can_replace_obsolete_receipt_reference(self):
        original = self.file(self.first, "Demo.m4b")
        save_output_group(self.data, "converted", self.association, self.first, [original])
        moved = original.replace(self.second / original.name)
        group, = self.copies()
        self.assertEqual(group.missing_files, (original,))
        link_group(self.data, self.owner, self.asin, [moved], group.kind, complete=group.counts_as_backup)
        replace_group_references(self.data, self.owner, self.asin, group, ())
        updated, = self.copies()
        self.assertTrue(updated.linked)
        self.assertTrue(updated.is_available)
        self.assertTrue(updated.counts_as_backup)
        self.assertEqual(updated.files, (moved,))

    def test_remove_missing_preserves_surviving_parts_without_complete_backup(self):
        first = self.file(self.first, "Part 1.mp3")
        second = self.file(self.first, "Part 2.mp3")
        save_output_group(self.data, "mp3", self.association, self.first, [first, second])
        moved = second.replace(self.second / second.name)
        group, = self.copies()
        self.assertEqual(group.missing_files, (second,))
        moved.replace(second)
        self.assertFalse(remove_missing_references(self.data, self.owner, self.asin, group))
        second.replace(moved)
        self.assertTrue(remove_missing_references(self.data, self.owner, self.asin, group))
        incomplete, = self.copies()
        self.assertEqual(incomplete.label, "Incomplete Audio")
        self.assertFalse(incomplete.counts_as_backup)
        self.assertFalse(incomplete.playable)
        self.assertEqual(incomplete.files, (first,))
        self.assertEqual(incomplete.status, "Incomplete")
        self.assertIsNone(preferred_playable([incomplete]))
        self.assertTrue(first.is_file())
        self.assertTrue(moved.is_file())

    def test_missing_attached_archive_reconciles_only_its_book(self):
        path = self.first / "Missing.m4b"
        present = self.file(self.first, "Other Book.m4b")
        attachment = self.data / "Receipts" / "portable.json"
        write_json(attachment, {"portable_receipts": [
            {**self.association, "root": str(self.first), "groups": {"conversion": [str(path)]}},
            {**self.association, "asin": "DEMO000002", "root": str(self.first),
             "groups": {"conversion": [str(present)]}},
        ]})
        group, = self.copies()
        self.assertEqual(group.receipt, attachment)
        self.assertFalse(group.managed)
        self.assertTrue(remove_missing_references(self.data, self.owner, self.asin, group))
        self.assertEqual(self.copies(), [])
        other, = inventory(self.data, {}, self.owner, "DEMO000002")
        self.assertEqual(other.files, (present,))
