# A `last LABEL` in a sub leaves its caller's block: a Leave after the call.
sub skip_it { last SKIP }
SKIP: { skip_it(); print "no\n" }
print "yes\n";
