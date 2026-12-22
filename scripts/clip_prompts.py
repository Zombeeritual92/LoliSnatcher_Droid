"""Rebuilds assets/ai/clip_prompts.json: CLIP text embeddings for the fixed descriptions the
look check compares images against. The phone only runs the image half of CLIP.

Needs the text model and tokenizer from Xenova/clip-vit-base-patch32 (onnx/text_model.onnx, tokenizer.json):
    pip install numpy onnxruntime "tokenizers<0.23"
    python clip_prompts.py <model dir> assets/ai/clip_prompts.json
"""
import json
import sys

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

GROUPS = {
    'photo': [
        'a photo of a real person',
        'a photograph of a naked woman',
        'a real photo of a celebrity',
        'a photoshopped picture of a real person',
        'a deepfake of a real person',
        'a photo of a real man',
        'an amateur photograph',
        'a collage of real photos',
    ],
    'drawing': [
        'an anime illustration',
        'a hentai drawing',
        'a cartoon',
        'a digital painting of a character',
        'a manga panel',
        'a drawing',
        'a comic page',
        'a pixel art image',
    ],
    'render3d': [
        'a 3d render',
        'a 3d cgi model',
        'a blender render',
        'a video game screenshot',
    ],
    'lowq': [
        'a blurry low quality image',
        'a low resolution jpeg with compression artifacts',
        'an ugly badly drawn sketch',
        'a crude amateur drawing',
    ],
    'hq': [
        'a high quality detailed image',
        'a beautiful professional illustration',
        'a sharp high resolution image',
    ],
}


def main():
    src, out = sys.argv[1], sys.argv[2]
    tok = Tokenizer.from_file(f'{src}/tokenizer.json')
    text = ort.InferenceSession(f'{src}/text_model.onnx')
    input_names = [i.name for i in text.get_inputs()]
    output_names = [o.name for o in text.get_outputs()]

    result = {'model': 'Xenova/clip-vit-base-patch32@6b7c523', 'logitScale': 100.0, 'groups': {}}
    for group, prompts in GROUPS.items():
        rows = []
        for prompt in prompts:  # one at a time, so no padding is needed
            ids = tok.encode(prompt).ids
            feeds = {'input_ids': np.array([ids], dtype=np.int64)}
            if 'attention_mask' in input_names:
                feeds['attention_mask'] = np.ones((1, len(ids)), dtype=np.int64)
            outs = dict(zip(output_names, text.run(None, feeds)))
            rows.append(outs['text_embeds'][0])
        emb = np.stack(rows)
        emb /= np.linalg.norm(emb, axis=-1, keepdims=True)
        result['groups'][group] = [[round(float(x), 5) for x in row] for row in emb]

    with open(out, 'w', encoding='utf-8') as f:
        json.dump(result, f, separators=(',', ':'))
    print('wrote', out)


if __name__ == '__main__':
    main()
