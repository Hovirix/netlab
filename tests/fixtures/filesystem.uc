const collect = loadfile(ARGV[0], { strict_declarations: true, raw_mode: true });
let metrics;
let calls;
const mounts = '/dev/root /rom squashfs ro 0 0\n' +
	'tmpfs /tmp tmpfs rw 0 0\n' +
	'/dev/loop0 /overlay f2fs rw,noatime 0 0\n' +
	'overlayfs:/overlay / overlay rw 0 0\n' +
	'tmpfs /dev tmpfs rw 0 0\n';
const stat = { frsize: 4096, bsize: 8192, blocks: 1893264, bavail: 1844175, flag: 1 };

function run(data, stats) {
	metrics = {};
	calls = 0;
	return call(collect, null, {
		fs: {
			readfile: (path) => { assert(path == '/proc/1/mounts'); return data; },
			statvfs: (path) => {
				assert(path == '/overlay/.node-exporter');
				calls++;
				return stats;
			},
		},
		gauge: (name) => {
			assert(!(name in metrics));
			return (labels, value) => { metrics[name] = { labels, value }; };
		},
	});
}

assert(run(mounts, stat));
assert(calls == 1);
assert(length(metrics) == 3);
for (let name, sample in metrics) {
	assert(sample.labels.device == '/dev/loop0');
	assert(sample.labels.mountpoint == '/overlay');
	assert(sample.labels.fstype == 'f2fs');
}
assert(metrics.node_filesystem_size_bytes.value == 1893264 * 4096);
assert(metrics.node_filesystem_avail_bytes.value == 1844175 * 4096);
// The bind mount is read-only; the backing host mount is writable.
assert(metrics.node_filesystem_readonly.value == 0);
assert(run(replace(mounts, 'rw,noatime', 'ro,noatime'), stat));
assert(metrics.node_filesystem_readonly.value == 1);
assert(run(mounts, { frsize: 4096, blocks: 100, bavail: 0 }));
assert(metrics.node_filesystem_avail_bytes.value == 0);
for (let data in [null, '', '/dev/root /rom squashfs ro 0 0\n',
	'/dev/loop0 /overlay f2fs invalid 0 0\n',
	'tmpfs /overlay tmpfs rw 0 0\n']) {
	assert(!run(data, stat));
	assert(length(metrics) == 0);
}
for (let stats in [null, {}, { frsize: 0, blocks: 100, bavail: 1 },
	{ frsize: 4096, blocks: 100, bavail: -1 }]) {
	assert(!run(mounts, stats));
	assert(length(metrics) == 0);
}
