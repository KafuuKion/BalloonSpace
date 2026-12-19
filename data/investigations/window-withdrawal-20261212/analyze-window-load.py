import csv, json, math, re, statistics, sys
from pathlib import Path
from bsol import read

root = Path(sys.argv[1])
results = {}
for shape in ('round', 'bunny'):
    trace_path = root / f'{shape}.log'
    area_ratios = {}
    for line in trace_path.read_text().splitlines():
        match = re.search(r'^trace .*? f(\d+) .*? area ([0-9.]+) selfX (\d+)', line)
        if match:
            frame_number, ratio, crossings = match.groups()
            area_ratios[int(frame_number)] = (float(ratio), int(crossings))
    path = next((root / shape / 'outlines').glob('*.bsol'))
    frames = read(path)['frames']
    start = next(i for i, frame in enumerate(frames) if frame['phase'] == 'leave')
    held = frames[start - 1]
    tracked = max(range(len(held['pts'])), key=lambda j: held['pts'][j][1])
    held_edges = [math.dist(a, b) for a, b in zip(held['pts'], held['pts'][1:] + held['pts'][:1])]
    measured = []
    peak_vertex_speed_during_withdrawal = 0.0
    for i in range(start - 1, len(frames)):
        frame = frames[i]
        points = frame['pts']
        roof = frame['windows'][0]
        top = max(p[1] for p in points)
        height = top - min(p[1] for p in points)
        width = max(p[0] for p in points) - min(p[0] for p in points)
        previous = frames[i - 1]
        dt = frame['t'] - previous['t']
        upper_speed = (top - max(p[1] for p in previous['pts'])) / dt
        if frame['phase'] == 'leave':
            speed = max(math.dist(a, b) for a, b in zip(points, previous['pts'])) / dt
            peak_vertex_speed_during_withdrawal = max(peak_vertex_speed_during_withdrawal, speed)
        tracking_speed = (points[tracked][1] - previous['pts'][tracked][1]) / dt
        edges = [math.dist(a, b) for a, b in zip(points, points[1:] + points[:1])]
        stretch = [length / ref for length, ref in zip(edges, held_edges) if ref > 0.0005]
        ratio, crossings = area_ratios[frame['n']]
        measured.append({
            'relative_frame': i - start, 'frame': frame['n'], 'phase': frame['phase'],
            'window_gap_mm': 1000 * (roof[1] - top),
            'upper_envelope_velocity_mm_s': 1000 * upper_speed,
            'tracked_material_vertex': tracked, 'tracked_top_vertex_velocity_mm_s': 1000 * tracking_speed,
            'window_contact_vertices': sum(1 for _, window_id in frame['contacts'] if window_id >= 0),
            'area_ratio': ratio, 'self_crossings': crossings, 'width_mm': 1000 * width, 'height_mm': 1000 * height,
            'perimeter_ratio_vs_held_shape': sum(edges) / sum(held_edges),
            'edge_p95_vs_held_shape': statistics.quantiles(stretch, n=20)[18], 'fill': frame['fill'],
        })
    first_separation = next((k for k in range(1, len(measured) - 2)
                             if all(sample['window_gap_mm'] > 1 for sample in measured[k:k + 3])), None)
    indices = {0, 1, 2, 4, 7, 9, 11, 13, 21, len(measured) - 1}
    if first_separation is not None:
        indices.update({first_separation - 1, first_separation, first_separation + 1})
    samples = [measured[k] for k in sorted(indices) if k < len(measured)]
    ppath = root / 'controlled-side' / f'reqj-{shape}-hsqz.csv'
    with ppath.open() as handle:
        pressure = list(csv.DictReader(handle))
    pressure_points = []
    for phase in ('settle', 'hold', 'retract', 'settle2'):
        rows = [row for row in pressure if row['phase'] == phase]
        for where, i in (('initial', 0), ('end', -1)):
            if rows:
                row = rows[i]
                pressure_points.append({'phase': phase, 'where': where,
                                        **{field: float(row[field]) for field in ('t','moles','dP','area','bodyW','lenA','lenB')}})
    results[shape] = {'raw_lid': str(path), 'direct_samples': samples, 'controlled_side_pressure': pressure_points,
                      'first_sustained_gap_over_1mm_relative_frame': (measured[first_separation]['relative_frame']
                                                                       if first_separation is not None else None),
                      'peak_sampled_vertex_speed_during_withdrawal_mps': peak_vertex_speed_during_withdrawal}
    print(shape, 'first sustained gap >1 mm', measured[first_separation]['relative_frame'] if first_separation is not None else None)
    for row in samples:
        fields = ('window_gap_mm','upper_envelope_velocity_mm_s','tracked_top_vertex_velocity_mm_s','window_contact_vertices',
                  'area_ratio','width_mm','height_mm','perimeter_ratio_vs_held_shape','edge_p95_vs_held_shape','fill')
        print(row['relative_frame'], *(round(row[k], 3) for k in fields))
    print('side pressure', [(p['phase'],p['where'],p['dP'],p['moles'],round(p['area']/pressure_points[1]['area'],3),p['bodyW']) for p in pressure_points])
(root / 'physics-load-analysis.json').write_text(json.dumps(results, ensure_ascii=False, indent=2) + '\n')
