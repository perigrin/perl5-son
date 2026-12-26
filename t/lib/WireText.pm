# ABOUTME: A wire as text, for a test that matches a regex against it: its Sereal document written
# ABOUTME: out as `"key" : value`, keys sorted. What stood before the document (stderr) is kept.
package WireText;
use v5.42.0;
no warnings 'experimental::builtin';
use builtin ();
use Exporter 'import';
use Sereal::Decoder ();
use SoN::Wire ();
our @EXPORT = qw(wire_text);

# wire_text($bytes) -- as above; bytes with no Sereal document in them are returned as they are.
sub wire_text ($bytes) {
    my $at = index $bytes // return, "=\xF3rl";
    return $bytes if $at < 0;
    return substr( $bytes, 0, $at ) . _text( SoN::Wire::by_name( Sereal::Decoder->new->decode( substr $bytes, $at ) ) );
}

sub _text ($d) {
    return '[' . join( ', ', map { _text($_) } @$d ) . ']' if ref $d eq 'ARRAY';
    return '{' . join( ', ', map { qq("$_" : ) . _text( $d->{$_} ) } sort keys %$d ) . '}' if ref $d eq 'HASH';
    return !defined $d ? 'null' : builtin::is_bool($d) ? ( $d ? 'true' : 'false' )
        : builtin::created_as_number($d) ? $d : '"' . $d =~ s/(["\\])/\\$1/gr . '"';
}

1;
