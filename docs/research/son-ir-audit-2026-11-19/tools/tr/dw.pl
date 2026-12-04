# usage: dw.pl FILE [graph-regex]  compact wire dump
use v5.42.0; use JSON::PP;
my ($f, $re) = @ARGV; $re //= '.';
my $j = qx($^X -I/tmp/claude-0/wt/au8-p/lib -MO=-q,SoN,json,not_package=SoN $f 2>/dev/null);
my $w = eval { decode_json($j) } or do { print "NO WIRE: $j\n"; exit };
print "refused: ", JSON::PP->new->canonical->encode($w->{refused}), "\n" if $w->{refused};
for my $g (sort keys $w->{methods}->%*) {
    next unless $g =~ /$re/;
    say "== $g";
    for my $n ($w->{methods}{$g}{nodes}->@*) {
        next unless $n;
        my $fl = $n->{fields} // {};
        my $fs = join ' ', map { my $v = $fl->{$_}; "$_=" . (ref $v ? JSON::PP->new->canonical->encode($v) : $v // 'null') } grep { !/^(file|line|package|param_names|const_type)$/ } sort keys %$fl;
        printf "%3d %-14s [%s]%s%s%s %s  %s\n", $n->{id}, $n->{op}, join(',', map { ref $_ ? JSON::PP->new->encode($_) : $_ // 'u' } ($n->{inputs} // [])->@*),
            (defined $n->{control_in} ? " c=" . (ref $n->{control_in} ? join('/', $n->{control_in}->@*) : $n->{control_in}) : ''),
            (defined $n->{mem_in} ? " m=" . (ref $n->{mem_in} ? join('/', $n->{mem_in}->@*) : $n->{mem_in}) : ''), ($n->{mem_out} ? ' MO' : ''), $n->{stamp} // '', substr($fs, 0, 110);
    }
}
