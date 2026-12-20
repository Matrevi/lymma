import unittest
from services.sync.restore import Recovery, Refused


class RestoreTests(unittest.TestCase):
    def setUp(self):
        self.log = []
        self.db = Recovery(self.log, 'a')
        self.db.write(1, 'allow')
        self.db.write(2, 'put', 'sample', 8)

    def test_restart(self):
        self.assertEqual(Recovery(self.log, 'a').read(), {'sample': 8})
        with self.assertRaises(Refused):
            Recovery(self.log, 'b').read()
        self.assertEqual(self.db.write(2, 'put', 'sample', 8), 'replayed')
        self.assertEqual(len(self.log), 6)

    def test_missing_primary(self):
        self.log.pop(3)
        self.assertEqual(self.db.read(), {'sample': 8})
        with self.assertRaises(Refused):
            self.db.write(3, 'allow')

    def test_fence(self):
        self.log[4]['snapshot'] = '{}'
        with self.assertRaises(Refused):
            self.db.read()
        self.log.pop()
        with self.assertRaises(Refused):
            self.db.read()

    def test_deleted(self):
        self.db.write(3, 'delete', 'sample')
        with self.assertRaises(Refused):
            self.db.write(4, 'put', 'sample', 8)
        self.db.write(5, 'erase')
        with self.assertRaises(Refused):
            self.db.write(6, 'put', 'sample', 8)
        with self.assertRaises(Refused):
            self.db.read()
