#!/usr/bin/env python3
"""Small dictionary-completeness compatibility smoke for frozen E2/E3 candidates."""

import argparse
import base64
from hashlib import sha256
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen
import wave


ROOT = Path(__file__).resolve().parent.parent
DATA = Path('/Users/elainexu/Desktop/Pomelo-asr-selection/eval/asr/local/datasets/asr-full100-v1')
OLD = Path('/Users/elainexu/Desktop/Pomelo-asr-selection/eval/asr/local/runs/2026-12-07-asr-dictionary-paired')
FRESH = ROOT / 'eval/asr/local/runs/2026-12-11-qwen-e2-end-to-end'
E3 = ROOT / 'eval/asr/local/runs/2026-12-11-e3-end-to-end'
OUT = ROOT / 'eval/asr/local/runs/2026-12-12-dictionary-correction-smoke'
CASES = {'H-MIX-02': 'ScopeNest', 'H-MIX-06': 'BrightLedger'}


def module(name):
    path = ROOT / 'scripts' / name
    spec = importlib.util.spec_from_file_location(path.stem.replace('-', '_'), path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


e2_gate = module('asr-correction-risk-gate-v4.py')
e3_gate = module('asr-correction-output-guard.py')
scorer = module('asr-correction-score.py')
e3_runner = module('asr-e3-end-to-end.py')


def read(path):
    return json.loads(path.read_text())


def wav(pcm):
    buffer = io.BytesIO()
    with wave.open(buffer, 'wb') as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(16000)
        audio.writeframes(pcm)
    return buffer.getvalue()


def request(url, payload, headers):
    started = time.monotonic()
    with urlopen(Request(url, data=json.dumps(payload, ensure_ascii=False).encode(),
                         headers=headers), timeout=90) as response:
        body = json.load(response)
    return body, round((time.monotonic() - started) * 1000, 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('replay_binary', type=Path)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    prompt_config = ROOT / 'eval/asr/runs/2026-12-09-correction-full100-v2-config.json'
    e2_config = read(ROOT / 'eval/asr/runs/2026-12-11-qwen-e2-end-to-end-config.json')
    e3_config = read(ROOT / 'eval/asr/runs/2026-12-11-e3-end-to-end-config.json')
    assert sha256(prompt_config.read_bytes()).hexdigest() == e3_config['sourceCorrectionConfigSHA256']
    assert e2_config['prompt'] == read(prompt_config)['prompt']
    prompt = e2_config['prompt']
    manifest = {r['id']: r for r in read(FRESH / 'input/case-manifest.json')}
    samples = {r['id']: r for r in read(DATA / 'reference-draft.json')['samples']}
    terms = [e['text'] for r in samples.values() for e in r.get('entities', [])
             if e['dictionaryRole'] == 'target']
    assert len(terms) == len(set(terms)) == 8
    assert args.replay_binary.is_file()
    for ident in CASES:
        case, sample = manifest[ident], samples[ident]
        assert sha256((DATA / sample['pcm']).read_bytes()).hexdigest() == case['audioSHA256']
        for model in ('qwen', 'elevenlabs'):
            old = read(OLD / model / f'{ident}-on.json')
            assert old['mode'] == 'on' and old['audioSHA256'] == case['audioSHA256']
            assert isinstance(old['text'], str) and 'error' not in old
    print('validated 2 clips, empty/one-term/eight-term conditions; references excluded from requests',
          flush=True)
    if args.dry_run:
        return
    OUT.mkdir(parents=True, exist_ok=True, mode=0o700)
    qwen_key = (Path('/Users/elainexu/Desktop/Pomelo/.qwen-singapore.key')).read_bytes().strip()
    google_key = (Path('/Users/elainexu/Desktop/Pomelo/.google.key')).read_text().strip()
    anthropic_key = (Path('/Users/elainexu/Desktop/Pomelo/.anthropic.key')).read_text().strip()
    eleven_key = subprocess.run(['security', 'find-generic-password', '-s',
                                 'com.elaineyxu.Pomelo.ElevenLabs', '-a', 'api-key', '-w'],
                                capture_output=True, check=True).stdout.strip()
    assert all((qwen_key, google_key, anthropic_key, eleven_key))
    outcomes = []
    for ident, term in CASES.items():
        case, sample = manifest[ident], samples[ident]
        audio = DATA / sample['pcm']
        for condition in ('empty', 'one_term', 'eight_terms'):
            if condition == 'empty':
                qwen = read(FRESH / 'qwen' / f'{ident}.json')
                eleven = read(E3 / 'elevenlabs' / f'{ident}.json')
                gemini = read(FRESH / 'E2' / f'{ident}.json')
                sonnet = read(E3 / 'sonnet' / f'{ident}.json')
            elif condition == 'eight_terms':
                qwen = read(OLD / 'qwen' / f'{ident}-on.json')
                eleven = read(OLD / 'elevenlabs' / f'{ident}-on.json')
            else:
                inputs = {}
                for model, key in (('qwen', qwen_key), ('elevenlabs', eleven_key)):
                    target = OUT / f'{ident}-{condition}-{model}.json'
                    if not target.exists():
                        process = subprocess.run([str(args.replay_binary), model, str(audio), term],
                                                 input=key, capture_output=True,
                                                 timeout=case['durationSeconds'] + 35,
                                                 check=True)
                        result = json.loads(process.stdout)
                        result.update(id=ident, model=model, condition=condition,
                                      dictionaryTerms=[term], audioSHA256=case['audioSHA256'])
                        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
                    inputs[model] = read(target)
                qwen, eleven = inputs['qwen'], inputs['elevenlabs']
            assert all(x.get('audioSHA256') == case['audioSHA256'] and
                       isinstance(x.get('text'), str) and not x.get('error') for x in (qwen, eleven))
            if condition != 'empty':
                gemini_path = OUT / f'{ident}-{condition}-gemini.json'
                if not gemini_path.exists():
                    parts = [{'text': json.dumps({'primary_transcript': qwen['text']}, ensure_ascii=False)},
                             {'inlineData': {'mimeType': 'audio/wav',
                                             'data': base64.b64encode(wav(audio.read_bytes())).decode()}}]
                    try:
                        body, ms = request(f'https://generativelanguage.googleapis.com/v1beta/models/{e2_config["model"]}:generateContent',
                                           {'systemInstruction': {'parts': [{'text': prompt}]},
                                            'contents': [{'role': 'user', 'parts': parts}],
                                            'generationConfig': e2_config['generationConfig']},
                                           {'x-goog-api-key': google_key, 'Content-Type': 'application/json'})
                        candidate = body['candidates'][0]
                        gemini = {'text': ''.join(p.get('text', '') for p in
                                                  candidate.get('content', {}).get('parts', [])).strip(),
                                  'finishReason': candidate['finishReason'],
                                  'usage': body.get('usageMetadata', {}), 'correctionMS': ms}
                    except HTTPError as error:
                        try:
                            detail = json.load(error).get('error', {})
                        except (ValueError, OSError):
                            detail = {}
                        gemini = {'text': None, 'finishReason': f'HTTP_{error.code}',
                                  'error': {'code': error.code, 'status': detail.get('status'),
                                            'message': str(detail.get('message', ''))[:180]}}
                    gemini.update(audioSHA256=case['audioSHA256'],
                                  primarySHA256=sha256(qwen['text'].encode()).hexdigest())
                    gemini_path.write_text(json.dumps(gemini, ensure_ascii=False, indent=2) + '\n')
                gemini = read(gemini_path)
                sonnet_path = OUT / f'{ident}-{condition}-sonnet.json'
                if not sonnet_path.exists():
                    payload = e3_runner.correction_payload(e3_config['correctionModel'], prompt,
                                                           qwen['text'], eleven['text'],
                                                           e3_config['maxOutputTokens'])
                    body, ms = request('https://api.anthropic.com/v1/messages', payload,
                                       {'x-api-key': anthropic_key,
                                        'anthropic-version': '2023-06-01',
                                        'Content-Type': 'application/json'})
                    sonnet = {'text': ''.join(p.get('text', '') for p in body.get('content', [])
                                              if p.get('type') == 'text').strip(),
                              'finishReason': body.get('stop_reason'), 'usage': body.get('usage', {}),
                              'correctionMS': ms, 'audioSHA256': case['audioSHA256'],
                              'primarySHA256': sha256(qwen['text'].encode()).hexdigest(),
                              'alternativeSHA256': sha256(eleven['text'].encode()).hexdigest()}
                    sonnet_path.write_text(json.dumps(sonnet, ensure_ascii=False, indent=2) + '\n')
                sonnet = read(sonnet_path)
            assert sonnet['finishReason'] == 'end_turn'
            if gemini['finishReason'] == 'STOP' and isinstance(gemini.get('text'), str):
                pinyin = e2_gate.pinyin_for_pairs([(qwen['text'], gemini['text'])])
                e2_final, e2_status, rejected = e2_gate.select_final(
                    qwen['text'], gemini['text'], gemini['finishReason'], pinyin)
            else:
                e2_final, e2_status, rejected = qwen['text'], 'correction_api_failure_fallback', []
            e3_final, e3_status = e3_gate.select_final(
                qwen['text'], eleven['text'], sonnet['text'], sonnet['finishReason'])
            reference = scorer.tokens(case['reference'], case['language'])
            private = {'id': ident, 'condition': condition, 'dictionaryTerms':
                       [] if condition == 'empty' else [term] if condition == 'one_term' else terms,
                       'reference': case['reference'], 'qwen': qwen['text'],
                       'elevenlabs': eleven['text'], 'gemini': gemini['text'], 'sonnet': sonnet['text'],
                       'E2V4': e2_final, 'E3Guard': e3_final,
                       'e2GuardStatus': e2_status, 'e3GuardStatus': e3_status,
                       'e2RejectedEdits': rejected}
            (OUT / f'{ident}-{condition}-comparison.json').write_text(
                json.dumps(private, ensure_ascii=False, indent=2) + '\n')
            result = {'id': ident, 'condition': condition,
                      'dictionaryTermCount': len(private['dictionaryTerms']),
                      'asrFinals': {'qwen': True, 'elevenlabs': True},
                      'correctionFinals': {'gemini': gemini['finishReason'] == 'STOP',
                                           'sonnet': True},
                      'geminiFailure': gemini.get('error'),
                      'guardStatuses': {'E2V4': e2_status, 'E3': e3_status},
                      'edits': {name: scorer.edits(reference, scorer.tokens(text, case['language']))
                                for name, text in (('E0', qwen['text']), ('E2V4', e2_final),
                                                   ('E3Guard', e3_final))},
                      'targetSpelling': 'BrightLetter' if ident == 'H-MIX-06' else 'ScopeNest',
                      'targetExactSpelling': {name: ('BrightLetter' if ident == 'H-MIX-06' else 'ScopeNest').lower()
                                              in text.lower() for name, text in
                                              (('E0', qwen['text']), ('E2V4', e2_final),
                                               ('E3Guard', e3_final))},
                      'targetIgnoringSpaces': {name: ('BrightLetter' if ident == 'H-MIX-06' else 'ScopeNest').lower()
                                              in ''.join(text.lower().split()) for name, text in
                                              (('E0', qwen['text']), ('E2V4', e2_final),
                                               ('E3Guard', e3_final))}}
            outcomes.append(result)
            print(ident, condition, result['edits'], result['guardStatuses'], flush=True)
    report = {'id': '2026-12-12-dictionary-correction-smoke',
              'scope': 'Two clips, three dictionary sizes; compatibility only, not mechanism selection. '
                       'Empty reuses the fresh 100 run; eight-term ASR reuses the prior paired dictionary run; '
                       'one-term ASR and nonempty-dictionary correction requests are fresh. '
                       'Reference text was excluded from all requests and guards.',
              'models': {'primaryASR': 'qwen3-asr-flash-realtime Singapore',
                         'alternativeASR': 'elevenlabs scribe_v3_live',
                         'E2': e2_config['model'], 'E3': e3_config['correctionModel']},
              'promptConfigSHA256': sha256(prompt_config.read_bytes()).hexdigest(),
              'asrReplayBinarySHA256': sha256(args.replay_binary.read_bytes()).hexdigest(),
              'audioSHA256': {ident: manifest[ident]['audioSHA256'] for ident in CASES},
              'eightDictionaryTerms': terms,
              'dictionarySentOnlyToASR': True,
              'priorDictionaryAB': 'eval/asr/runs/2026-12-07-asr-dictionary-paired.json',
              'rows': outcomes}
    correction_cost = {'geminiUSD': 0.0, 'sonnetUSD': 0.0}
    for ident in CASES:
        for condition in ('one_term', 'eight_terms'):
            gemini = read(OUT / f'{ident}-{condition}-gemini.json')
            sonnet = read(OUT / f'{ident}-{condition}-sonnet.json')
            usage = gemini.get('usage', {})
            correction_cost['geminiUSD'] += (2 * usage.get('promptTokenCount', 0) +
                                             12 * (usage.get('candidatesTokenCount', 0) +
                                                   usage.get('thoughtsTokenCount', 0))) / 1_000_000
            usage = sonnet.get('usage', {})
            correction_cost['sonnetUSD'] += (2 * usage.get('input_tokens', 0) +
                                             10 * usage.get('output_tokens', 0)) / 1_000_000
    report['newCalls'] = {'qwenStreaming': 2, 'elevenLabsStreaming': 2,
                          'geminiE2': 4, 'sonnetE3': 4}
    report['newInferenceCostEstimate'] = {
        'qwenCNY': round(sum(manifest[i]['durationSeconds'] for i in CASES) * 2.376 / 3600, 6),
        'elevenLabsUSD': round(sum(manifest[i]['durationSeconds'] for i in CASES) * .22 / 3600, 6),
        **{key: round(value, 6) for key, value in correction_cost.items()}}
    path = ROOT / 'eval/asr/runs/2026-12-12-dictionary-correction-smoke.json'
    path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
