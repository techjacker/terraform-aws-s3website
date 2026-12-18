// CloudFront Function (cloudfront-js-2.0), viewer-request.
// Rendered by Terraform templatefile(): do not use JS template literals here.
//
// 1. www.<domain> -> 301 to https://<domain><uri>?<query>
// 2. Directory-style URIs get index.html appended (S3 website-endpoint
//    behaviour, which an Origin Access Control origin doesn't provide).

var DOMAIN = '${domain}';
var WWW_HOST = 'www.' + DOMAIN;

// Query string values are passed through exactly as CloudFront supplies them;
// they are not re-encoded.
function queryString(querystring) {
  var parts = [];
  var keys = Object.keys(querystring);
  for (var i = 0; i < keys.length; i++) {
    var key = keys[i];
    var param = querystring[key];
    var values = param.multiValue ? param.multiValue : [param];
    for (var j = 0; j < values.length; j++) {
      parts.push(values[j].value === '' ? key : key + '=' + values[j].value);
    }
  }
  return parts.length > 0 ? '?' + parts.join('&') : '';
}

function handler(event) {
  var request = event.request;
  var host = request.headers.host ? request.headers.host.value.toLowerCase() : '';

  if (host === WWW_HOST) {
    return {
      statusCode: 301,
      statusDescription: 'Moved Permanently',
      headers: {
        location: { value: 'https://' + DOMAIN + request.uri + queryString(request.querystring) },
      },
    };
  }

  var uri = request.uri;
  if (uri.endsWith('/')) {
    request.uri = uri + 'index.html';
  } else if (uri.substring(uri.lastIndexOf('/') + 1).indexOf('.') === -1) {
    request.uri = uri + '/index.html';
  }

  return request;
}
