import React from 'react';
import { AbsoluteFill, Composition, Series } from 'remotion';
import { Dictation, Dream, Intro, Learn, Numbers, Outro, Studio } from './Scenes';
import { FONT } from './ui';

const SCENES: [React.FC, number][] = [
	[Intro, 90],
	[Dictation, 360],
	[Learn, 330],
	[Dream, 300],
	[Studio, 210],
	[Numbers, 210],
	[Outro, 150],
];
const TOTAL = SCENES.reduce((n, [, d]) => n + d, 0);

const Promo: React.FC = () => (
	<AbsoluteFill style={{ fontFamily: FONT, background: '#F6F3EC' }}>
		<Series>
			{SCENES.map(([S, d], i) => (
				<Series.Sequence key={i} durationInFrames={d}>
					<S />
				</Series.Sequence>
			))}
		</Series>
	</AbsoluteFill>
);

export const Root: React.FC = () => (
	<Composition id="Promo" component={Promo} durationInFrames={TOTAL} fps={30} width={1920} height={1080} />
);
