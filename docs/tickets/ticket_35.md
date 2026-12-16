
  # #35 Verify Micropub endpoint against Indigenous client in Docker (closed) 
                                                                              
  @lumenpink created 2026-09-21 22:14                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated Docker Compose environment to test Indieinabox as a     
  compliant Micropub server and media endpoint against Indigenous or compliant
  Micropub clients.                                                           
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/indigenous/docker-
  compose.yml) running Indigenous mock or test harness.                       
  2. Test note creation, article posting with Markdown, photo/audio/video     
  uploads, and updates/deletions.                                             
  3. Verify IndieAuth token authorization and scope enforcement.              
  4. Independent execution: can be started and stopped without affecting other
  services.                                                                   

