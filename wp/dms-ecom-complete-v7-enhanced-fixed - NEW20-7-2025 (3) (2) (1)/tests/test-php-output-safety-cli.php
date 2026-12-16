<?php
/**
 * Prevent byte-order marks or whitespace before PHP opening tags.
 */

$root = dirname( __DIR__ );
$iterator = new RecursiveIteratorIterator(
	new RecursiveDirectoryIterator( $root, FilesystemIterator::SKIP_DOTS )
);
$failures = array();

foreach ( $iterator as $file ) {
	if ( ! $file->isFile() || 'php' !== strtolower( $file->getExtension() ) ) {
		continue;
	}
	$handle = fopen( $file->getPathname(), 'rb' );
	if ( false === $handle ) {
		$failures[] = $file->getPathname() . ': unreadable';
		continue;
	}
	$prefix = fread( $handle, 8 );
	fclose( $handle );
	if ( "\xEF\xBB\xBF" === substr( (string) $prefix, 0, 3 ) ) {
		$failures[] = $file->getPathname() . ': UTF-8 BOM';
		continue;
	}
	if ( '<?php' !== substr( (string) $prefix, 0, 5 ) ) {
		$failures[] = $file->getPathname() . ': bytes before PHP opening tag';
	}
}

if ( ! empty( $failures ) ) {
	fwrite( STDERR, "FAIL: PHP output-safety regression\n" . implode( "\n", $failures ) . "\n" );
	exit( 1 );
}

fwrite( STDOUT, "PASS: no PHP file emits BOM/whitespace before its opening tag\n" );
