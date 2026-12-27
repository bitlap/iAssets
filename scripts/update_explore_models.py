"""Generate the offline OpenCode text model catalog. Review endpoints before release."""
import json
import re
import sys
from pathlib import Path
from urllib.request import urlopen

# Only data is imported. No SDK, custom headers, code or auth configuration.
bases = {
    'aihubmix': 'https://aihubmix.com/v1',
    'venice': 'https://api.venice.ai/api/v1',
    'cohere': 'https://api.cohere.ai/compatibility/v1',
    'openai': 'https://api.openai.com/v1',
    'google': 'https://generativelanguage.googleapis.com/v1beta',
    'anthropic': 'https://api.anthropic.com/v1',
    'mistral': 'https://api.mistral.ai/v1',
    'groq': 'https://api.groq.com/openai/v1',
    'xai': 'https://api.x.ai/v1',
    'togetherai': 'https://api.together.xyz/v1',
    'cerebras': 'https://api.cerebras.ai/v1',
    'perplexity': 'https://api.perplexity.ai',
    'deepinfra': 'https://api.deepinfra.com/v1/openai',
    'vercel': 'https://ai-gateway.vercel.sh/v1',
}
formats = {
    '@ai-sdk/amazon-bedrock': 'converse',
    '@ai-sdk/anthropic': 'messages',
    '@ai-sdk/google': 'generate',
    '@ai-sdk/openai': 'responses',
}


def generate(data):
    for provider, config in sorted(data.items()):
        for model, value in sorted(config['models'].items()):
            modes = value.get('modalities', {})
            text = all('text' in modes.get(k, ['text']) for k in ('input', 'output'))
            override = value.get('provider') or {}
            api = override.get('api') or config.get('api') or bases.get(provider, '')
            sdk = override.get('npm') or config.get('npm')
            if not re.fullmatch(r'https://[a-zA-Z0-9.-]+(?:/[\w./-]*)?', api):
                api = ''
            yield [provider, config['name'], model, value['name'],
                   formats.get(sdk, 'chat'), api.rstrip('/'), text]


if __name__ == '__main__':
    if len(sys.argv) > 1:
        data = json.loads(Path(sys.argv[1]).read_bytes())
    else:
        with urlopen('https://models.dev/api.json', timeout=30) as response:
            data = json.load(response)
    rows = [json.dumps(row, ensure_ascii=False) for row in generate(data)]
    target = Path(__file__).resolve().parents[1] / 'assets/explore/models.json'
    target.write_text('[\n' + ',\n'.join(rows) + '\n]\n', encoding='utf-8')
    print(f'{len(data)} providers, {len(rows)} models')
