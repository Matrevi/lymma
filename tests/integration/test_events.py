"""使用 Linux 标准库独立核对双端共享夹具和规格中的样例。"""

import json
import os
import unittest
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURE_DIR = ROOT / 'packages/training-core/Tests/Fixtures/Sync'
FIXTURE = FIXTURE_DIR / 'set-confirmed-v1.json'
DELETED_FIXTURE = FIXTURE_DIR / 'set-deleted-v1.json'
ACK_FIXTURE = FIXTURE_DIR / 'ack-v1.json'
STAMP = '%Y-%m-%dT%H:%M:%SZ'


def parse_utc(text):
    parsed = datetime.strptime(text, STAMP)
    if parsed.strftime(STAMP) != text:
        raise ValueError('非 UTC 整秒时间')
    return parsed


def confirmation(event):
    if event['schema'] != 1 or event['kind'] != 'setConfirmed' or event['source'] != 'phone':
        raise ValueError('不支持的手机事件')
    issued = parse_utc(event['recordedAtUTC'])
    payload = event['payload']
    deadline = parse_utc(payload['restUntilUTC'])
    return payload['confirmedReps'], (deadline - issued).total_seconds()


def deletion(event):
    if event['schema'] != 1 or event['kind'] != 'setDeleted' or event['source'] != 'phone':
        raise ValueError('不支持的删除事件')
    if event['sequence'] <= 0 or event['elapsedMs'] < 0:
        raise ValueError('非法头部计数')
    parse_utc(event['recordedAtUTC'])
    payload = event['payload']
    if payload['revision'] <= 0:
        raise ValueError('非法修订号')
    return payload['setID'], payload['revision']


def event_ack(event):
    if event['schema'] != 1 or event['kind'] != 'ack' or event['source'] != 'watch':
        raise ValueError('不支持的回执事件')
    if event['sequence'] <= 0 or event['elapsedMs'] < 0:
        raise ValueError('非法头部计数')
    parse_utc(event['recordedAtUTC'])
    return event['payload']['ackedEventID']


class TrainingEventTests(unittest.TestCase):
    def setUp(self):
        self.event = json.loads(FIXTURE.read_text(encoding='utf-8'))

    def test_round_trip_contract(self):
        spec = (ROOT / 'docs/specs/training-interfaces-v1.md').read_text(encoding='utf-8')
        fence = chr(96) * 3
        sample = spec.split(fence + 'json\n', 1)[1].split(fence, 1)[0]
        self.assertEqual(self.event, json.loads(sample))
        self.assertEqual(confirmation(self.event), (8, 51))

    def test_reject_unsupported_envelope(self):
        for field, invalid in [('schema', 2), ('source', 'watch'), ('kind', 'unknown')]:
            with self.assertRaises(ValueError):
                confirmation({**self.event, field: invalid})

    def test_set_deleted_v1_fixture(self):
        deleted = json.loads(DELETED_FIXTURE.read_text(encoding='utf-8'))
        self.assertEqual(deleted['sessionID'], self.event['sessionID'])
        self.assertEqual(
            deletion(deleted),
            (self.event['payload']['setID'], 2),
        )
        for field, invalid in [('schema', 2), ('source', 'watch'), ('kind', 'setConfirmed')]:
            with self.assertRaises(ValueError):
                deletion({**deleted, field: invalid})
        with self.assertRaises(ValueError):
            deletion({**deleted, 'payload': {**deleted['payload'], 'revision': 0}})

    def test_ack_v1_fixture(self):
        ack = json.loads(ACK_FIXTURE.read_text(encoding='utf-8'))
        self.assertEqual(ack['sessionID'], self.event['sessionID'])
        self.assertEqual(event_ack(ack), self.event['eventID'])
        for field, invalid in [('schema', 2), ('source', 'phone'), ('kind', 'setDeleted')]:
            with self.assertRaises(ValueError):
                event_ack({**ack, field: invalid})


if __name__ == '__main__':
    tests = unittest.defaultTestLoader.loadTestsFromTestCase(TrainingEventTests)
    report = ET.Element('testsuite', name='TrainingEvents')
    errors = 0
    for test in tests:
        result = unittest.TestResult()
        test.run(result)
        case = ET.SubElement(report, 'testcase', classname='TrainingEventTests', name=test.id())
        for _, details in result.errors + result.failures:
            ET.SubElement(case, 'failure').text = details
            print(details)
            errors += 1
        for _, reason in result.skipped:
            ET.SubElement(case, 'skipped', message=reason)
    report.set('tests', str(len(report)))
    report.set('failures', str(errors))
    ET.ElementTree(report).write(os.environ['JUNIT_FILE'], encoding='utf-8', xml_declaration=True)
    print(f'双端夹具联测 {len(report)} 项，失败 {errors} 项')
    raise SystemExit(1 if errors or not len(report) else 0)
