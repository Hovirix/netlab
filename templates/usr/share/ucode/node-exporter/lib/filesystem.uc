// Read host mount flags: the jail's read-only bind mount is not the host state.
const mounts = fs.readfile('/proc/1/mounts');
if (mounts == null)
	return false;

for (let line in split(mounts, '\n')) {
	const fields = split(line, /\s+/);
	if (length(fields) < 4 || fields[1] != '/overlay')
		continue;
	if (fields[2] in ['overlay', 'tmpfs', 'squashfs'])
		return false;

	// An empty directory exposes backing-filesystem statistics, not its contents.
	const stat = fs.statvfs('/overlay/.node-exporter');
	if (stat == null || !(stat.frsize > 0) || !(stat.blocks > 0) ||
		!(stat.bavail >= 0))
		return false;

	const options = split(fields[3], ',');
	if (!('ro' in options) && !('rw' in options))
		return false;
	const labels = { device: fields[0], mountpoint: '/overlay', fstype: fields[2] };
	gauge('node_filesystem_size_bytes')(labels, stat.blocks * stat.frsize);
	gauge('node_filesystem_avail_bytes')(labels, stat.bavail * stat.frsize);
	gauge('node_filesystem_readonly')(labels, 'ro' in options ? 1 : 0);
	return true;
}

return false;
