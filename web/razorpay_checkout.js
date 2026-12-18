// Opens Razorpay Checkout as a dialog in this tab. checkout.js is fetched
// only when a clinic starts a plan. Resolves "paid", "dismissed" or
// "unsupported"; the server's verified webhook decides what was paid.
window.uviloRazorpayCheckout = function (options) {
  return new Promise(function (resolve) {
    var settled = false;
    function done(value) {
      if (!settled) {
        settled = true;
        resolve(value);
      }
    }
    function open() {
      try {
        var rzp = new window.Razorpay(Object.assign({}, options, {
          handler: function () { done('paid'); },
          modal: { ondismiss: function () { done('dismissed'); } }
        }));
        rzp.open();
      } catch (e) {
        done('unsupported');
      }
    }
    if (window.Razorpay) {
      open();
      return;
    }
    var script = document.createElement('script');
    script.src = 'https://checkout.razorpay.com/v1/checkout.js';
    script.onload = open;
    script.onerror = function () { done('unsupported'); };
    document.head.appendChild(script);
  });
};
